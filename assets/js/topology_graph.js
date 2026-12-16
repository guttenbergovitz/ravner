import cytoscape from "../vendor/cytoscape-dagre"

const LAYER_COLORS = {
  core: { bg: "#fef3c7", border: "#d97706", text: "#78350f" },
  governance: { bg: "#e0f2fe", border: "#0284c7", text: "#0c4a6e" },
  domains: { bg: "#dcfce7", border: "#16a34a", text: "#14532d" },
  infrastructure: { bg: "#f3e8ff", border: "#9333ea", text: "#581c87" },
  repositories: { bg: "#f1f5f9", border: "#475569", text: "#0f172a" },
  dependencies: { bg: "#ffedd5", border: "#ea580c", text: "#7c2d12" }
}

const KIND_SHAPES = {
  application: "round-rectangle",
  datastore: "barrel",
  person: "ellipse",
  domain: "round-hexagon",
  infrastructure_node: "diamond",
  external_service: "round-octagon",
  repository: "round-tag"
}

function buildElements(graph, visibleLayers) {
  const layerSet = new Set(["core", ...(visibleLayers || [])])
  const nodes = (graph.nodes || []).filter((n) => layerSet.has(n.layer))
  const nodeIds = new Set(nodes.map((n) => n.id))

  const cyNodes = nodes.map((n) => {
    const palette = LAYER_COLORS[n.layer] || LAYER_COLORS.repositories
    let borderColor = palette.border
    let borderWidth = n.kind === "application" ? 3 : 1.5

    if (n.status === "critical") {
      borderColor = "#dc2626"
      borderWidth = 3
    } else if (n.status === "warning") {
      borderColor = "#d97706"
      borderWidth = 2.5
    } else if (n.status === "healthy" && n.kind !== "application") {
      borderColor = "#16a34a"
    }

    return {
      data: {
        id: n.id,
        label: n.subtitle ? `${n.label}\n(${n.subtitle})` : n.label,
        kind: n.kind,
        layer: n.layer,
        status: n.status,
        bgColor: palette.bg,
        borderColor,
        borderWidth,
        textColor: palette.text,
        shape: KIND_SHAPES[n.kind] || "round-rectangle"
      }
    }
  })

  const cyEdges = (graph.edges || [])
    .filter((e) => nodeIds.has(e.source) && nodeIds.has(e.target))
    .map((e) => ({
      data: {
        id: e.id,
        source: e.source,
        target: e.target,
        label: e.label || "",
        lineStyle: e.style === "dashed" ? "dashed" : "solid"
      }
    }))

  return [...cyNodes, ...cyEdges]
}

function downloadBlob(filename, content, mimeType) {
  const blob = new Blob([content], { type: mimeType })
  const url = URL.createObjectURL(blob)
  const link = document.createElement("a")
  link.href = url
  link.setAttribute("download", filename)
  document.body.appendChild(link)
  link.click()
  document.body.removeChild(link)
  URL.revokeObjectURL(url)
}

export const TopologyGraph = {
  mounted() {
    this.graph = JSON.parse(this.el.dataset.graph || "{}")
    this.layers = JSON.parse(this.el.dataset.layers || "[]")
    this.direction = this.el.dataset.direction || "LR"

    this.cy = cytoscape({
      container: this.el,
      elements: buildElements(this.graph, this.layers),
      minZoom: 0.25,
      maxZoom: 2.5,
      wheelSensitivity: 0.2,
      style: [
        {
          selector: "node",
          style: {
            shape: "data(shape)",
            label: "data(label)",
            "text-wrap": "wrap",
            "text-max-width": "150px",
            "text-valign": "center",
            "text-halign": "center",
            "font-size": "10px",
            "font-family": "DM Sans, ui-sans-serif, system-ui, sans-serif",
            color: "data(textColor)",
            "background-color": "data(bgColor)",
            "border-color": "data(borderColor)",
            "border-width": "data(borderWidth)",
            width: "label",
            height: "label",
            padding: "12px"
          }
        },
        {
          selector: "node[kind = 'application']",
          style: {
            "font-weight": "bold",
            "font-size": "11px",
            padding: "16px"
          }
        },
        {
          selector: "edge",
          style: {
            width: 1.5,
            "line-color": "#94a3b8",
            "target-arrow-color": "#94a3b8",
            "target-arrow-shape": "triangle",
            "curve-style": "bezier",
            "line-style": "data(lineStyle)",
            label: "data(label)",
            "font-size": "9px",
            color: "#64748b",
            "text-background-color": "#ffffff",
            "text-background-opacity": 0.85,
            "text-background-padding": "2px",
            "text-rotation": "autorotate"
          }
        },
        {
          selector: ".dimmed",
          style: {
            opacity: 0.2
          }
        },
        {
          selector: ".highlighted",
          style: {
            opacity: 1,
            "z-index": 10
          }
        },
        {
          selector: "edge.highlighted",
          style: {
            "line-color": "#0f172a",
            "target-arrow-color": "#0f172a",
            width: 2.5
          }
        }
      ]
    })

    this.runLayout()

    this.cy.on("tap", "node", (evt) => {
      const node = evt.target
      const neighborhood = node.closedNeighborhood()
      this.cy.elements().addClass("dimmed").removeClass("highlighted")
      neighborhood.removeClass("dimmed").addClass("highlighted")
      if (this.el.dataset.select !== "off") this.pushEvent("topology_select_node", { id: node.id() })
    })

    this.cy.on("tap", (evt) => {
      if (evt.target === this.cy) {
        this.cy.elements().removeClass("dimmed highlighted")
        if (this.el.dataset.select !== "off") this.pushEvent("topology_select_node", { id: null })
      }
    })

    this.handleEvent("topology_update", ({ layers, direction }) => {
      if (layers) this.layers = layers
      if (direction) this.direction = direction
      this.cy.elements().remove()
      this.cy.add(buildElements(this.graph, this.layers))
      this.runLayout()
    })

    this.handleEvent("topology_fit", () => {
      this.cy.fit(undefined, 32)
    })

    this.handleEvent("topology_zoom", ({ factor }) => {
      const nextZoom = Math.min(2.5, Math.max(0.25, this.cy.zoom() * factor))
      this.cy.zoom({
        level: nextZoom,
        renderedPosition: { x: this.el.clientWidth / 2, y: this.el.clientHeight / 2 }
      })
    })

    this.handleEvent("topology_export_png", ({ filename }) => {
      const dataUrl = this.cy.png({ full: true, scale: 2, bg: "#ffffff" })
      const link = document.createElement("a")
      link.href = dataUrl
      link.setAttribute("download", filename || "topology.png")
      document.body.appendChild(link)
      link.click()
      document.body.removeChild(link)
    })

    this.handleEvent("topology_download_text", ({ filename, content, mime }) => {
      downloadBlob(filename, content, mime || "text/plain;charset=utf-8;")
    })
  },

  runLayout() {
    if (!this.cy) return
    const layout = this.cy.layout({
      name: "dagre",
      rankDir: this.direction || "LR",
      nodeSep: 42,
      rankSep: 78,
      edgeSep: 16,
      padding: 28,
      animate: false
    })
    layout.run()
    this.cy.fit(undefined, 32)
  },

  destroyed() {
    if (this.cy) {
      this.cy.destroy()
      this.cy = null
    }
  }
}
