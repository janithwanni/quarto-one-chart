# flow

**Flowcharts and diagrams that are native in every Quarto format.** Write a diagram
as a few lines of text. `flow` draws it as TikZ in PDFs made with LaTeX, with
Typst's own drawing commands in PDFs made with Typst, and as inline SVG in HTML.
You get the same layout everywhere, text in your document's own fonts, and nothing
extra to install: no Chrome, Node.js, Graphviz or internet connection.

📖 **Documentation:** https://janithwanni.github.io/quarto-one-chart/:
[Guide](https://janithwanni.github.io/quarto-one-chart/guide.html) ·
[Examples](https://janithwanni.github.io/quarto-one-chart/examples.html) ·
example PDFs made with [LaTeX](https://janithwanni.github.io/quarto-one-chart/examples-latex.pdf)
and with [Typst](https://janithwanni.github.io/quarto-one-chart/examples-typst.pdf)

![A pipeline diagram drawn by flow: raw data is cleaned and validated, then modelled and reported, with invalid records fixed and sent back.](images/hero.svg)

<sub>Every picture in this README was drawn by `flow` itself (see
[`flow-export`](#save-a-diagram-as-an-svg-file)).</sub>

## Contents

- [Why flow?](#why-flow)
- [Install](#install)
- [Quick start](#quick-start)
- [A short tour](#a-short-tour)
- [Using flow with R and Python](#using-flow-with-r-and-python)
- [Options](#options)
- [Output formats](#output-formats)
- [Building and hosting these docs](#building-and-hosting-these-docs)
- [Limitations](#limitations)

## Why flow?

Quarto's built-in `{mermaid}` and `{dot}` cells look great in HTML. In PDF, though,
they become **PNG screenshots** taken with a headless Chrome browser. `flow` takes
a different approach:

|  | `flow` | Built-in Mermaid / Graphviz |
|---|---|---|
| PDF via LaTeX or Typst | vector drawing with real, selectable text | PNG screenshot |
| Extra software | none | Chrome or Chrome Headless Shell |
| Fonts and math in labels | your document's fonts; LaTeX, Typst or MathJax math | browser fonts in an image |
| Same picture in every format | yes, the layout is computed once | depends on the renderer |
| Syntax | short syntax of its own, plus most Mermaid flowcharts and Graphviz `digraph`s | Mermaid or DOT |

## Install

```bash
quarto add janithwanni/quarto-one-chart
```

This puts the filter in `_extensions/flow/`, which you should commit with your
project. Then turn it on in a document's YAML header or in `_quarto.yml`:

```yaml
filters:
  - flow
```

Requires Quarto 1.4 or later.

## Quick start

````markdown
```{flow}
#| label: fig-first
#| fig-cap: "Three lines of text become a numbered, captioned figure."
idea -> draft -> review -> publish
review -> draft [label="revise", dash=dashed]
```

See @fig-first.
````

<img src="images/quickstart.svg" alt="idea → draft → review → publish, with a dashed 'revise' edge from review back to draft." width="150">

The diagram is an ordinary Quarto figure, so `label`, `fig-cap`, `fig-alt` and
`@fig-` cross-references work as they do for plots.

> [!TIP]
> If a document's **only** cells are `{flow}` cells, add `engine: markdown` to its
> YAML header. Otherwise Quarto sees an unfamiliar cell language and tries to start
> Jupyter. Documents that also contain R or Python chunks need nothing extra.

## A short tour

### Shapes: native, or Mermaid's bracket syntax

````markdown
```{flow}
direction: LR
a([Start]) --> b[/Read input/] --> c{Valid?}
c -->|yes| d[[Process]] --> e[(Store)]
c -->|no| f>Reject] --> g(((End)))
```
````

![A left-to-right flowchart using stadium, parallelogram, diamond, subroutine, cylinder, flag and double-circle shapes.](images/shapes.svg)

There are 18 shapes: `box`, `rounded`, `stadium`, `subroutine`, `cylinder`,
`circle`, `doublecircle`, `ellipse`, `diamond`, `hexagon`, `parallelogram`
(and `-alt`), `trapezoid` (and `-alt`), `flag`, `note`, `document`, `point` and
`none`.

### Edges

| Operator | Meaning |
|---|---|
| `->`, `-->` | arrow |
| `--`, `---` | line, no arrowhead |
| `-.->` | dashed |
| `==>` | thick |
| `<->` | arrowheads at both ends |
| `--o`, `--x` | circle or cross head |
| `-->\|text\|`, `-- text -->` | labelled edge |
| `a -> b & c` | fan out to several nodes |

Edge attributes: `label`, `color`, `stroke-width`, `dash`, `head`/`tail`
(`normal`, `open`, `circle`, `dot`, `cross`, `diamond`, `odiamond`, `tee`, `none`),
ports `from`/`to` (`n`, `e`, `s`, `w`, …, or `a:e -> b:w`), `route`, `minlen`,
`animate` and `style=invis`.

### Groups, which can be nested

````markdown
```{flow}
direction: LR
group app "Application" [fill=#f0f9ff, stroke=#7dd3fc] {
  group api "API" { gw[Gateway]; auth[Auth] }
  group store "Storage" { db[(Postgres)]; cache[(Redis)] }
}
user((User)) -> gw
gw -> auth
gw -> db
gw -> cache
```
````

![Nested groups: an Application group containing an API group (Gateway, Auth) and a Storage group (Postgres, Redis), with a User node outside.](images/groups.svg)

### Reusable styles

Define a look once and reuse it, much like a JointJS shape definition. Mermaid's
`classDef` and `class` also work.

````markdown
```{flow}
style decision [shape=diamond, fill=#fff7ed, stroke=#ea580c, text=#7c2d12]
style terminal [shape=stadium, fill=#1e293b, stroke=#1e293b, text=#ffffff]
node [shape=rounded]

start[Start]:::terminal --> load[Load data] --> ok{Complete?}:::decision
ok -->|yes| analyse[Analyse] --> done[Done]:::terminal
ok -->|no| impute[Impute] --> analyse
```
````

<img src="images/styles.svg" alt="A top-to-bottom flowchart with dark Start and Done terminals and an orange 'Complete?' decision." width="180">

### Layout: directions and edge routing

`direction:` can be `TB`, `LR`, `BT` or `RL`. `routing:` can be `spline` (the
default), `ortho` or `straight`.

````markdown
```{flow}
direction: LR
routing: ortho
req[Request] -> lb{Load<br>balancer}
lb -> a[Server A] & b[Server B] & c[Server C]
a & b & c -> db[(Database)]
```
````

![A request goes to a load balancer, which fans out to three servers that all connect to one database, drawn with right-angled edges.](images/routing.svg)

### Paste Mermaid or Graphviz

Most Mermaid flowcharts work unchanged:

````markdown
```{flow}
flowchart LR
  A[Christmas] -->|Get money| B(Go shopping)
  B --> C{Let me think}
  C -->|One| D[Laptop]
  C -->|Two| E[iPhone]
  C -->|Three| F[Car]
```
````

![The classic Mermaid 'Christmas' flowchart, drawn by flow.](images/mermaid.svg)

So do Graphviz `digraph { … }` blocks with `rankdir`, `node [...]`/`edge [...]`
defaults and `subgraph cluster_* { label="…" }`.

### Labels are Markdown

Labels can use **bold**, *italics*, `code`, links, `<br>` line breaks and math
such as `$y = X\beta$`. Math is typeset by LaTeX, by Typst, or by MathJax in HTML.

### More

The [Guide](https://janithwanni.github.io/quarto-one-chart/guide.html) covers
themes (`default`, `neutral`, `forest`, `sunset`, `mono`, and `brand` from
`_brand.yml`), colours, ports, self-loops, sub-figure layouts, links, tooltips,
hover highlighting, animated edges, dark mode and accessibility.

## Using flow with R and Python

`flow` works in documents with R chunks, Python chunks, or both: the knitr engine
(with reticulate for Python), the Jupyter engine, and `engine: markdown`. A diagram
can be written three ways:

| Syntax | When to use it |
|---|---|
| ```` ```{flow} ```` | The usual choice. It looks like any other cell, and options go in `#\|` lines. |
| ```` ```flow ```` | A plain fence that engines never touch. Use it when code *generates* the diagram. |
| ```` ```{.flow #fig-x fig-cap="…"} ```` | Options as Pandoc attributes. |

`flow` runs **after** your code has executed, so R or Python can write diagrams
from data. Print a `flow` block from a chunk with `output: asis`:

````markdown
```{r}
#| output: asis
edges <- data.frame(from = c("Ingest", "Clean", "Clean"),
                    to   = c("Clean", "Model", "Archive"))
cat("```flow",
    "#| label: fig-pipeline",
    "#| fig-cap: \"Generated from a data frame.\"",
    "direction: LR",
    sprintf("%s -> %s", edges$from, edges$to),
    "```", sep = "\n")
```
````

````markdown
```{python}
#| output: asis
deps = {"gateway": ["auth", "orders"], "orders": ["db"]}
print("\n".join(["```flow", "direction: LR",
                 *[f"{a} -> {b}" for a, bs in deps.items() for b in bs],
                 "```"]))
```
````

<details>
<summary>How <code>{flow}</code> cells survive knitr</summary>

knitr doesn't know a `flow` language. It prints a harmless *"Unknown language
engine 'flow'"* warning, strips the cell's `#|` options, and with `echo: false`
drops the cell altogether. `flow` re-reads your source `.qmd`, lines its chunks up
with the placeholders knitr leaves behind (allowing for `include: false` and
`output: asis` chunks), and restores each cell with its options. If the alignment
can't be verified, it falls back to matching echoed code and warns about any cell
it couldn't place. To avoid the warning entirely, use ```` ```flow ```` fences. To
show a `{flow}` cell literally inside a code block, write `{{flow}}`, as with
`{{r}}`.
</details>

## Options

Options can be set as `#|` lines, as lines inside the diagram (`direction: LR`),
as attributes on `{.flow}`, or for a whole document under `flow:` in the YAML
header.

| Option | Values | Default |
|---|---|---|
| `direction` | `TB`/`TD`, `LR`, `BT`, `RL` | `TB` |
| `routing` | `spline`, `ortho`, `straight` | `spline` |
| `theme` | `default`, `neutral`, `forest`, `sunset`, `mono`, `brand` | `default` |
| `font-size` | points | `10` |
| `ranksep` / `nodesep` | spacing between layers / between nodes in a layer (pt) | `44` / `26` |
| `group-padding` | padding inside groups (pt) | `14` |
| `interactive` | hover highlighting in HTML | `true` |
| `label`, `fig-cap`, `fig-alt` | Quarto figure options | |
| `echo` | `true` (show source) or `fenced` (source with fences) | `false` |
| `file` | read the diagram from a file | |
| `flow-export` | also save a standalone SVG to this path | |

```yaml
flow:            # document-wide defaults
  theme: neutral
  direction: LR
  colors:        # override individual palette entries
    node-fill: "#fefce8"
```

### Save a diagram as an SVG file

`#| flow-export: images/diagram.svg` writes a standalone SVG of the diagram, in any
output format. This README's pictures were made that way, from the cells in
[`index.qmd`](index.qmd) and [`guide.qmd`](guide.qmd).

## Output formats

| Format | What `flow` produces |
|---|---|
| `pdf` (LaTeX) | a `tikzpicture` using no TikZ libraries, scaled down to `\linewidth` if wider |
| `typst` | built-in `curve` / `place` / `box` calls with no `@preview` packages, so it compiles offline |
| `html`, `revealjs`, websites | inline SVG with hover highlighting, links, tooltips, animation and light/dark colours |
| anything else (`docx`, `gfm`, …) | a standalone SVG image |

## Building and hosting these docs

The documentation site is a Quarto website in this repository:

```text
_quarto.yml           website config (output-dir: docs)
index.qmd             home page
guide.qmd             user guide
examples.qmd          every feature (HTML + LaTeX PDF + Typst PDF); uses R and Python
diagrams/             an external .flow file used by the examples
images/               SVGs exported for this README
_extensions/flow/     the filter
docs/                 the rendered site, served by GitHub Pages
_freeze/              cached R/Python results, so re-rendering doesn't need them
```

To publish it on GitHub Pages:

1. Replace `janithwanni` with your GitHub user or organisation name, in this README and
   in `_quarto.yml`, `index.qmd` and `guide.qmd`:

   ```bash
   grep -rl janithwanni README.md _quarto.yml index.qmd guide.qmd | xargs sed -i '' 's/janithwanni/your-name/g'   # macOS
   ```

2. Render the site. This needs TeX for the LaTeX PDF; Typst is bundled with Quarto:

   ```bash
   quarto render
   ```

   `examples.qmd` runs R and Python the first time it is rendered (this needs R
   with knitr and reticulate, and Python). The results are frozen in `_freeze/`,
   so later renders reuse them unless the code changes.

3. Commit `docs/`, `_freeze/` and `images/`, and push.
4. On GitHub, go to **Settings → Pages**. Set *Source* to **Deploy from a branch**,
   choose branch **main** and folder **/docs**, and save.

The site appears at `https://<your-name>.github.io/quarto-one-chart/` after a
minute or two. Re-run `quarto render` and push whenever the docs change.

## How it works

```text
your text (flow · Mermaid · DOT)
  → parse.lua      graph model
  → layout.lua     layered layout: cycle breaking, ranking, crossing reduction, coordinates
  → build.lua      styles, node sizes, edge routing, label placement, groups → drawing primitives
  → backend-tikz.lua / backend-typst.lua / backend-svg.lua
```

All geometry is computed once, in Lua, so every format draws the same picture.
Labels are parsed by Pandoc and written out in each format's own markup.

## Limitations

- **Label widths:** these are estimated from font metrics, so an unusual font can
  leave a box slightly tight or roomy. `width=` on a node fixes it.
- **Dense graphs:** the layout is a simplified Graphviz `dot`. It works well for
  flowcharts and pipelines, but in very dense graphs edges can pass close to
  unrelated nodes.
- **Unsupported syntax:** only Mermaid *flowcharts* are understood (not sequence,
  Gantt and other diagram types). From Graphviz, HTML labels, records and
  `rank=same` aren't supported.
- **Word:** the SVG is embedded. Install `rsvg-convert` if you also want PNG
  copies for older versions of Word.
