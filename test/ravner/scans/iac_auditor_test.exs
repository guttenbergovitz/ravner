defmodule Ravner.Scans.IacAuditorTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.IacAuditor

  defp rules(issues), do: Enum.map(issues, & &1.rule_id) |> Enum.sort()

  describe "auditable?/1" do
    test "Dockerfile variants and workflows at any depth" do
      assert IacAuditor.auditable?("Dockerfile")
      assert IacAuditor.auditable?("services/api/Dockerfile.prod")
      assert IacAuditor.auditable?("Containerfile")
      assert IacAuditor.auditable?(".github/workflows/ci.yml")
      assert IacAuditor.auditable?("sub/.github/workflows/deploy.yaml")
      refute IacAuditor.auditable?("README.md")
      refute IacAuditor.auditable?("config/Dockerfile.md.txt")
      refute IacAuditor.auditable?("ci/workflows/ci.yml")
    end
  end

  describe "Dockerfile" do
    test "clean multi-stage image with pinned base and non-root final user" do
      df = """
      FROM node:20.11-alpine AS build
      RUN npm ci
      FROM node:20.11-alpine
      USER app
      CMD ["node", "server.js"]
      """

      assert IacAuditor.audit("Dockerfile", df) == []
    end

    test "no USER in the final stage is DOCKER-001, even if a build stage has one" do
      df = """
      FROM node:20 AS build
      USER builder
      FROM node:20
      CMD ["node"]
      """

      assert rules(IacAuditor.audit("Dockerfile", df)) == ["DOCKER-001"]
    end

    test "explicit root is DOCKER-001" do
      assert rules(IacAuditor.audit("Dockerfile", "FROM alpine:3.20\nUSER root\n")) == [
               "DOCKER-001"
             ]
    end

    test "latest and missing tags are DOCKER-002" do
      assert rules(IacAuditor.audit("Dockerfile", "FROM node:latest\nUSER a\n")) == ["DOCKER-002"]
      assert rules(IacAuditor.audit("Dockerfile", "FROM node\nUSER a\n")) == ["DOCKER-002"]
    end

    test "a registry port is not mistaken for a tag" do
      assert rules(IacAuditor.audit("Dockerfile", "FROM localhost:5000/app\nUSER a\n")) == [
               "DOCKER-002"
             ]

      assert IacAuditor.audit("Dockerfile", "FROM localhost:5000/app:1.2\nUSER a\n") == []
    end

    test "digest pins the image; FROM scratch is not flagged" do
      assert IacAuditor.audit(
               "Dockerfile",
               "FROM node@sha256:#{String.duplicate("a", 64)}\nUSER a\n"
             ) == []

      assert IacAuditor.audit("Dockerfile", "FROM scratch\nUSER 1000\n") == []
    end

    test "flags after --platform and AS aliases are read correctly" do
      assert IacAuditor.audit("Dockerfile", "FROM --platform=linux/amd64 node:20 AS b\nUSER a\n") ==
               []

      assert rules(
               IacAuditor.audit("Dockerfile", "FROM --platform=linux/amd64 node AS b\nUSER a\n")
             ) == ["DOCKER-002"]
    end

    test "build-argument base image is DOCKER-004, not silently passed" do
      issues = IacAuditor.audit("Dockerfile", "ARG BASE=node:20\nFROM ${BASE}\nUSER a\n")
      assert rules(issues) == ["DOCKER-004"]
      assert hd(issues).severity == "low"
    end

    test "secret-looking ENV with a literal value is DOCKER-003" do
      df = "FROM node:20\nENV API_TOKEN=abc123\nUSER a\n"
      assert rules(IacAuditor.audit("Dockerfile", df)) == ["DOCKER-003"]
    end

    test "ENV with TOKEN only in the value, or a variable reference, is not flagged" do
      assert IacAuditor.audit("Dockerfile", "FROM node:20\nENV APP=TOKEN_STORE\nUSER a\n") == []

      assert IacAuditor.audit(
               "Dockerfile",
               "FROM node:20\nENV DB_PASSWORD=$DB_PASSWORD\nUSER a\n"
             ) == []
    end

    test "a multi-line ENV continuation is read" do
      df = "FROM node:20\nENV A=1 \\\n    DB_PASSWORD=hunter2\nUSER a\n"
      assert rules(IacAuditor.audit("Dockerfile", df)) == ["DOCKER-003"]
    end
  end

  describe "GitHub workflow" do
    test "SHA-pinned action is clean" do
      wf = "    - uses: actions/checkout@#{String.duplicate("b", 40)} # v4\n"
      assert IacAuditor.audit(".github/workflows/ci.yml", wf) == []
    end

    test "tag-pinned action is GHA-001" do
      wf = "    - uses: actions/checkout@v4\n"
      issues = IacAuditor.audit(".github/workflows/ci.yml", wf)
      assert rules(issues) == ["GHA-001"]
      assert hd(issues).line_number == 1
    end

    test "local and docker actions are not checked for SHA" do
      wf = "    - uses: ./.github/actions/build\n    - uses: docker://alpine:3.20\n"
      assert IacAuditor.audit(".github/workflows/ci.yml", wf) == []
    end

    test "pull_request_target is GHA-002" do
      wf = "on:\n  pull_request_target:\n    types: [opened]\n"
      assert rules(IacAuditor.audit(".github/workflows/ci.yml", wf)) == ["GHA-002"]
    end

    test "a commented pull_request_target line is not flagged" do
      wf = "# pull_request_target is disabled here\non: push\n"
      assert IacAuditor.audit(".github/workflows/ci.yml", wf) == []
    end
  end

  describe "audit_files/1" do
    test "audits only auditable paths and sorts by path" do
      files = %{
        "src/app.ex" => "FROM not-a-dockerfile",
        "Dockerfile" => "FROM node\n",
        ".github/workflows/ci.yml" => "    - uses: actions/checkout@v4\n"
      }

      issues = IacAuditor.audit_files(files)

      assert Enum.map(issues, & &1.file_path) |> Enum.uniq() == [
               ".github/workflows/ci.yml",
               "Dockerfile"
             ]

      assert "DOCKER-002" in rules(issues)
      assert "GHA-001" in rules(issues)
    end
  end

  describe "Bitbucket Pipelines" do
    test "flags an image without a tag and a pipe on latest" do
      content = """
      image: node
      pipelines:
        default:
          - step:
              script:
                - pipe: atlassian/aws-s3-deploy:latest
      """

      rules = IacAuditor.audit("bitbucket-pipelines.yml", content) |> Enum.map(& &1.rule_id)

      assert "BITBUCKET-001" in rules
      assert "BITBUCKET-002" in rules
    end

    test "pinned images and pipes raise nothing" do
      content = """
      image: node:20.11.1
      pipelines:
        default:
          - step:
              image: python:3.12@sha256:abc123
              script:
                - pipe: atlassian/aws-s3-deploy:1.4.0
      """

      assert IacAuditor.audit("bitbucket-pipelines.yml", content) == []
    end

    test "is auditable at the repository root only" do
      assert IacAuditor.auditable?("bitbucket-pipelines.yml")
      refute IacAuditor.auditable?("services/api/bitbucket-pipelines.yml")
    end
  end
end
