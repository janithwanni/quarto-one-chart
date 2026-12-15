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

- [How flow compares](#how-flow-compares)
- [Install](#install)
- [Quick start](#quick-start)
- [A short tour](#a-short-tour)
- [Using flow with R and Python](#using-flow-with-r-and-python)
- [Options](#options)
- [Output formats](#output-formats)
- [Building and hosting these docs](#building-and-hosting-these-docs)
- [Limitations](#limitations)

## How flow compares

Mermaid, Graphviz and JointJS are excellent tools, each built for a different job.
Mermaid makes quick diagrams in Markdown and web pages. Graphviz lays out graphs of
any size automatically. JointJS builds interactive diagramming applications in the
browser. `flow` does one job: diagrams **in Quarto documents** that look native in
every output format.

|  | **flow** | **Mermaid** | **Graphviz** | **JointJS** |
|---|---|---|---|---|
| What it is | Quarto filter (pure Lua) | JavaScript library with a text syntax | C toolkit with the DOT language | JavaScript library for interactive diagram apps |
| How you write a diagram | short text syntax; also reads Mermaid flowcharts and DOT graphs | text | DOT text | JavaScript code |
| Diagram types | flowcharts and node-and-edge diagrams | many: flowchart, sequence, class, state, ER, Gantt, … | any graph | anything you build |
| Layout | layered (like Graphviz `dot`) | layered (dagre, or ELK) | several engines: `dot`, `neato`, `fdp`, `circo`, `twopi`, … | manual, or the DirectedGraph plugin |
| HTML | inline SVG | SVG drawn in the browser | SVG | interactive SVG in the browser |
| PDF via LaTeX | **native TikZ**: vector, in the document's fonts | in Quarto: PNG from headless Chrome | in Quarto: PNG from headless Chrome; outside Quarto: PDF from `dot`, or TikZ via the separate `dot2tex` tool | none (browser only) |
| PDF via Typst | **native Typst drawing** | in Quarto: PNG from headless Chrome | in Quarto: PNG from headless Chrome | none |
| Needs installing | nothing beyond Quarto | Chrome for Quarto's PDF output; Node.js + mermaid-cli outside Quarto | Chrome for Quarto's PDF output; the Graphviz program outside Quarto | a JavaScript build in your page |
| Labels and pictures | Markdown and math; 2,151 bundled icons and 92 brand logos as vector paths; PNG / JPEG / SVG images | Markdown strings; math via KaTeX; Font Awesome and registered icon packs; image nodes (recent versions) | plain text or HTML-like tables; images via the `image` attribute | SVG markup and images you add in code |
| Quarto figures | numbered, `@fig-` references, sub-figures, generated alt text | yes (built-in cell) | yes (built-in cell) | no, manual embedding |
| Theming | 6 themes, `_brand.yml` colours, follows light/dark mode | themes and theme variables | per-graph attributes | CSS and code |
| Interactivity | HTML only: hover highlighting, click-to-trace paths, Markdown tooltips, zoom / full screen / SVG download, links, animated edges | click links and callbacks | links and tooltips in SVG | full: drag, connect and edit shapes; editors and undo in the commercial JointJS+ |

### What only flow gives you

- **Native vector diagrams in LaTeX *and* Typst PDFs.** Diagrams are drawn by the
  same engine as your text. Labels are real, selectable text in your document's
  fonts, sharp at any zoom, and math in a label is typeset like math in the body.
  In Quarto, Mermaid and Graphviz cells reach PDF as PNG screenshots; JointJS has
  no PDF route.
- **Nothing to install.** It's pure Lua running inside Quarto: no Chrome, Node.js,
  Graphviz program or network. It works offline and in CI as-is.
- **The same picture in every format.** The layout is computed once, so the HTML
  page, the LaTeX PDF and the Typst PDF show the same diagram.
- **Several syntaxes in one.** Write `flow`'s short syntax, or paste a Mermaid
  flowchart or a Graphviz `digraph`. Reusable named styles work much like JointJS
  shape definitions.
- **Diagrams that behave like Quarto figures.** They get numbers, `@fig-`
  cross-references, captions, sub-figure layouts, generated alt text, `_brand.yml`
  colours and dark mode.
- **Code can write diagrams.** `flow` runs after R and Python have executed, so a
  chunk with `output: asis` can generate a diagram from your data.

### When another tool is the better choice

- **Mermaid:** for sequence diagrams, Gantt charts, class, ER and state diagrams,
  mind maps and other non-flowchart types, or when the diagram must display
  directly in GitHub Markdown, which renders Mermaid natively.
- **Graphviz:** for very large or dense graphs, non-hierarchical layouts
  (force-directed, circular, radial), and record or HTML-table labels.
- **JointJS:** for interactive applications where readers drag, connect and edit
  shapes in the browser.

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
(`normal`, `empty`, `open`, `circle`, `dot`, `cross`, `diamond`, `odiamond`, `tee`, `none`),
ports `from`/`to` (`n`, `e`, `s`, `w`, …, or `a:e -> b:w`), `route`, `minlen`,
`animate` and `style=invis`.

`rank same a b` puts nodes on one layer. `rank min`/`rank max` pin them to the
first or last layer, and `source`/`sink` do the same but keep that layer to
themselves.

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
defaults, `subgraph cluster_* { label="…" }` and `{ rank=same; a; b }`.

### Labels are Markdown

Labels can use **bold**, *italics*, `code`, links, `<br>` line breaks and math
such as `$y = X\beta$`. Math is typeset by LaTeX, by Typst, or by MathJax in HTML.

### Icons: 2,151 outline icons and 92 brand logos, bundled

Icons are drawn as vector paths in every format, so they stay sharp in PDFs and
need no fonts or downloads. `icon=name` uses [Lucide](https://lucide.dev/icons)
(ISC licence), `icon=si:name` uses a brand logo from
[Simple Icons](https://simpleicons.org) (CC0), and `icon=file.svg` uses your own
single-colour SVG.

````markdown
```{flow}
direction: LR
analyst [icon=user, label="Analyst"]
lake [icon=database, label="Data lake"]
model [icon=brain-circuit, label="Model"]
report [icon=file-chart-column, label="Report"]
alert [icon=bell, label="Alert", icon-position=left, icon-color=crimson]
analyst -> lake -> model -> report
model -> alert
```
````

![Analyst, data lake, model and report nodes, each with an outline icon above its label, and a red bell icon beside 'Alert'.](images/icons.svg)

````markdown
```{flow}
direction: LR
node [icon-color=brand]
r [icon=si:r, label="R"]
py [icon=si:python, label="Python"]
duck [icon=si:duckdb, label="DuckDB"]
quarto [icon=si:quarto, label="Quarto"]
gh [icon=si:github, label="", shape=circle, icon-color=#24292f]
r & py -> duck -> quarto -> gh
```
````

![R and Python logos feeding DuckDB, then Quarto, then an icon-only GitHub node, each logo in its brand colour.](images/brands.svg)

Icon attributes: `icon-size` (pt), `icon-color` (a colour, or `brand` for the
logo's official colour) and `icon-position` (`top` or `left`).

### Images

`image=` puts a picture in a node: a photo, a screenshot, or a plot saved by R or
Python earlier in the same document.

````markdown
```{flow}
direction: LR
raw [icon=sheet, label="faithful.csv"]
plot [image=media/histogram.png, label="Eruption times", shape=rounded]
badge [image=media/badge.svg, label="Checks passed", shape=none]
raw -> plot -> badge
```
````

![A spreadsheet icon leads to a node showing a histogram, then to an SVG 'checks passed' badge.](images/images.svg)

| Image type | HTML | PDF via LaTeX | PDF via Typst |
|---|---|---|---|
| PNG, JPEG | ✓ | ✓ | ✓ |
| SVG | ✓ | ✓ drawn as TikZ paths | ✓ |
| GIF, WebP | ✓ | – | ✓ |
| PDF | – | ✓ | ✓ |

### Interactivity, in HTML only

In HTML pages:
- **hovering over** or tabbing to a node highlights its neighbours and shows its
  Markdown tooltip;
- **clicking** a node (or pressing Enter) traces its whole upstream and downstream
  path;
- a **toolbar** zooms, resets, goes full screen and downloads the diagram as SVG;
- Ctrl/⌘ + scroll zooms, and you can drag to pan;
- `link=` makes a node a link, and `animate=true` makes an edge move.

PDF and Word output get the same diagram as a static picture, with none of this.
Try it on the [Examples page](https://janithwanni.github.io/quarto-one-chart/examples.html#interactivity-html).

```text
node [tooltip="**Markdown** and $math$", link="https://…"]
a -> b [animate=true, tooltip="shown on hover"]
#| interactive: false     ← static SVG
#| toolbar: false         ← keep hover and tracing, hide the toolbar
```

### More

The [Guide](https://janithwanni.github.io/quarto-one-chart/guide.html) covers
themes (`default`, `neutral`, `forest`, `sunset`, `mono`, and `brand` from
`_brand.yml`), colours, ports, self-loops, sub-figure layouts, the full icon and
image reference, every interaction, dark mode and accessibility.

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
`output: asis` chunks), and restores each cell with its options. In a book
rendered to a single file (PDF, Typst, Word, EPUB) it reads every chapter listed
in `book.chapters` and `book.appendices`, in order. If the alignment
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
| `interactive` | interactivity in HTML: hover, tracing, tooltips, toolbar | `true` |
| `toolbar` | the zoom / full screen / download toolbar in HTML | `true` |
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
media/                images used in the examples (one is made by an R chunk)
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
  Gantt and other diagram types). From Graphviz, HTML labels and records
  aren't supported.
- **Brand logos** are trademarks of their owners. Simple Icons provides the
  artwork under CC0, not permission to use the marks.
- **Word:** the SVG is embedded. Install `rsvg-convert` if you also want PNG
  copies for older versions of Word.
