defmodule Ravner.Integrations.Connections.Catalogue do
  @moduledoc "What each outside service needs and where its administrator finds it."

  @type field :: %{
          name: String.t(),
          key: String.t() | nil,
          label: String.t(),
          type: String.t(),
          hint: String.t() | nil,
          placeholder: String.t() | nil,
          required?: boolean(),
          secret?: boolean(),
          address?: boolean(),
          shared?: boolean()
        }

  @type service :: %{
          id: String.t(),
          kind: :email | :sms | :chat | :tickets | :repositories,
          label: String.t(),
          guide: [String.t()],
          url: String.t() | nil,
          switch: {String.t(), String.t()} | nil,
          fields: [field()]
        }

  # name, label and options of each field. `secret` hides the value for good, `address` is
  # where secrets are sent, `shared` belongs to more than one service.
  @sender [
    {"from_address", "Sender address",
     type: "email", placeholder: "ravner@example.com", shared: true},
    {"from_name", "Sender name", optional: true, placeholder: "Ravner", shared: true}
  ]

  @services [
    {:email, "smtp", "SMTP server",
     guide: [
       "Ask whoever runs your mail server for the address, port and account.",
       "Use a port with STARTTLS, usually 587."
     ],
     fields:
       @sender ++
         [
           {"smtp_host", "Server", placeholder: "smtp.example.com", address: true},
           {"smtp_port", "Port", type: "number", optional: true, hint: "587 if empty"},
           {"smtp_username", "User name", optional: true},
           {"smtp_password", "Password", optional: true, secret: true}
         ]},
    {:email, "aws_ses", "Amazon SES",
     guide: [
       "In Amazon SES verify the sender address or its domain.",
       "In IAM create an access key for a user who may only call ses:SendRawEmail."
     ],
     url: "https://console.aws.amazon.com/ses/",
     fields:
       @sender ++
         [
           {"ses_region", "Region", placeholder: "eu-central-1"},
           {"ses_access_key", "Access key ID", []},
           {"ses_secret_key", "Secret access key", secret: true}
         ]},
    {:email, "sendgrid", "SendGrid",
     guide: [
       "Verify the sender address or its domain.",
       "Create an API key with restricted access: Mail Send only."
     ],
     url: "https://app.sendgrid.com/settings/api_keys",
     fields: @sender ++ [{"sendgrid_api_key", "API key", secret: true}]},
    {:email, "mailgun", "Mailgun",
     guide: ["Add and verify your sending domain.", "Create a sending key for that domain."],
     url: "https://app.mailgun.com/",
     fields:
       @sender ++
         [
           {"mailgun_domain", "Sending domain", placeholder: "mg.example.com"},
           {"mailgun_api_key", "Sending key", secret: true}
         ]},
    {:email, "postmark", "Postmark",
     guide: ["Verify the sender address or its domain.", "Copy the API token of the server."],
     url: "https://account.postmarkapp.com/servers",
     fields: @sender ++ [{"postmark_api_key", "Server API token", secret: true}]},
    {:sms, "twilio", "Twilio",
     guide: ["The account SID and the auth token are on the first page of the Twilio console."],
     url: "https://console.twilio.com/",
     fields: [
       {"twilio_account_sid", "Account SID", placeholder: "AC..."},
       {"twilio_auth_token", "Auth token", secret: true},
       {"twilio_from_number", "Sender number", type: "tel", placeholder: "+48123456789"}
     ]},
    {:sms, "aws_sns", "Amazon SNS",
     guide: ["In IAM create an access key for a user who may only call sns:Publish."],
     url: "https://console.aws.amazon.com/sns/",
     fields: [
       {"sns_region", "Region", placeholder: "eu-central-1"},
       {"sns_access_key", "Access key ID", []},
       {"sns_secret_key", "Secret access key", secret: true},
       {"sns_sender_id", "Sender name", optional: true, placeholder: "Ravner"}
     ]},
    {:chat, "teams", "Microsoft Teams",
     guide: [
       "In Teams open Workflows and add a flow that starts when a webhook request is received.",
       "Let it post to the channel you want, then copy the address it shows."
     ],
     fields: [{"secret", "Webhook address", type: "url", secret: true, key: "webhook_url"}]},
    {:chat, "slack", "Slack",
     guide: [
       "Create a Slack app and switch on Incoming Webhooks.",
       "Add a webhook to the channel you want, then copy its address."
     ],
     url: "https://api.slack.com/apps",
     fields: [{"secret", "Webhook address", type: "url", secret: true, key: "webhook_url"}]},
    {:chat, "discord", "Discord",
     guide: ["Open the channel settings, Integrations, Webhooks. Add one and copy its address."],
     fields: [{"secret", "Webhook address", type: "url", secret: true, key: "webhook_url"}]},
    {:chat, "telegram", "Telegram",
     guide: [
       "Write to @BotFather, create a bot and copy its token.",
       "Add the bot to the group that should get the messages."
     ],
     url: "https://t.me/BotFather",
     fields: [
       {"secret", "Bot token", secret: true, key: "bot_token"},
       {"chat_id", "Chat or group ID", placeholder: "-1001234567890"}
     ]},
    {:tickets, "jira", "Jira",
     guide: [
       "Use an account that may browse the project and create work items in it.",
       "Create an API token for that account."
     ],
     url: "https://id.atlassian.com/manage-profile/security/api-tokens",
     fields: [
       {"base_url", "Jira address",
        type: "url", placeholder: "https://company.atlassian.net", address: true},
       {"email", "Account e-mail", type: "email"},
       {"api_token", "API token", secret: true},
       {"project_key", "Project key", placeholder: "SEC"},
       {"issue_type", "Work item type", optional: true, hint: "Task if empty"}
     ]},
    {:tickets, "github_issues", "GitHub Issues",
     guide: ["Create a fine-grained token for one repository with Issues: read and write."],
     url: "https://github.com/settings/personal-access-tokens",
     fields: [
       {"default_repo", "Repository", placeholder: "company/repository"},
       {"token", "Token", secret: true}
     ]},
    {:repositories, "bitbucket", "Bitbucket",
     guide: [
       "Create an access token with Repositories: read, under the settings of the workspace or of one repository."
     ],
     url: "https://bitbucket.org/",
     fields: [
       {"workspace", "Workspace", placeholder: "company"},
       {"repo_slug", "Repository", optional: true, hint: "Only for a token of one repository"},
       {"token", "Access token", secret: true}
     ]},
    {:repositories, "github", "GitHub",
     guide: [
       "Create a fine-grained token for the organization with Contents: read and Metadata: read."
     ],
     url: "https://github.com/settings/personal-access-tokens",
     fields: [
       {"workspace", "Organization or user", placeholder: "company"},
       {"token", "Token", secret: true}
     ]},
    {:repositories, "gitlab", "GitLab",
     guide: ["Create a group access token with the scopes read_api and read_repository."],
     fields: [
       {"workspace", "Group or user", placeholder: "company"},
       {"base_url", "Address of your own GitLab",
        type: "url",
        optional: true,
        hint: "Empty for gitlab.com",
        placeholder: "https://git.example.com/api/v4"},
       {"token", "Token", secret: true}
     ]}
  ]

  @groups [
    email: "E-mail",
    sms: "Text messages",
    chat: "Team chat",
    tickets: "Tickets",
    repositories: "Code repositories"
  ]

  @doc "Kinds in display order with their label and services."
  @spec groups() :: [{atom(), String.t(), [service()]}]
  def groups do
    for {kind, label} <- @groups, do: {kind, label, Enum.filter(all(), &(&1.kind == kind))}
  end

  @spec get(String.t()) :: service() | nil
  def get(id), do: Enum.find(all(), &(&1.id == id))

  defp all, do: Enum.map(@services, &service/1)

  defp service({kind, id, label, opts}) do
    %{
      id: id,
      kind: kind,
      label: label,
      guide: opts[:guide],
      url: opts[:url],
      switch: switch(kind, id),
      fields: Enum.map(opts[:fields], &field(kind, id, &1))
    }
  end

  defp field(kind, id, {name, label, opts}) do
    %{
      name: name,
      key: key(kind, id, opts[:key] || name),
      label: label,
      type: opts[:type] || "text",
      hint: opts[:hint] || (opts[:optional] && "Optional") || nil,
      placeholder: opts[:placeholder],
      required?: !opts[:optional],
      secret?: !!opts[:secret],
      address?: !!opts[:address],
      shared?: !!opts[:shared]
    }
  end

  # The keys the senders read in `Ravner.DeliverySettings`.
  defp key(:email, _id, name), do: "email_" <> name
  defp key(:sms, _id, name), do: "sms_" <> name
  defp key(:chat, id, name), do: "chatops_#{id}_#{name}"
  defp key(:tickets, id, name), do: "#{id}_#{name}"
  defp key(:repositories, _id, _name), do: nil

  # The setting that turns the service on.
  defp switch(:email, id), do: {"email_provider", id}
  defp switch(:sms, id), do: {"sms_provider", id}
  defp switch(:chat, id), do: {"chatops_#{id}_enabled", "true"}
  defp switch(:tickets, id), do: {"#{id}_enabled", "true"}
  defp switch(:repositories, _id), do: nil
end
