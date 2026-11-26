/// The browser's default styles: block and inline display, margins, headings,
/// lists, links, form controls and the hidden head. Colours that differ
/// between a light and a dark `color-scheme` are system colors or
/// `light-dark()`, which the element's own scheme resolves.
const String userAgentCss = '''
html { display: block; color: canvastext; }
head, link, meta, script, style, title, base, template, noscript, area,
datalist, param, [hidden] { display: none; }
body { display: block; margin: 8px; }
address, article, aside, blockquote, center, details, dialog, dir, div, dd, dl,
dt, fieldset, figcaption, figure, footer, form, header, hgroup, main, menu, nav,
ol, p, pre, section, summary, ul, h1, h2, h3, h4, h5, h6, hr, legend,
caption, search, xmp, listing, plaintext { display: block; }
address, article, aside, blockquote, caption, center, dd, dir, div, dl, dt,
figcaption, figure, footer, form, h1, h2, h3, h4, h5, h6, header, hgroup, hr,
legend, li, main, menu, nav, ol, p, pre, search, section, summary, ul, table,
thead, tbody, tfoot, tr, td, th { unicode-bidi: isolate; }
li { display: list-item; }
table { display: table; box-sizing: border-box; border-spacing: 2px; border-collapse: separate; }
thead { display: table-header-group; }
tbody { display: table-row-group; }
tfoot { display: table-footer-group; }
col, colgroup { display: none; }
slot { display: contents; }
tr { display: table-row; }
td, th { display: table-cell; padding: 1px; vertical-align: inherit; }
tbody, thead, tfoot { vertical-align: middle; }
tr { vertical-align: inherit; }
thead, tbody, tfoot, tr { border-color: inherit; }
th { font-weight: bold; text-align: center; }
caption { text-align: -webkit-center; }
center { text-align: -webkit-center; }
p { margin-block: 1em; margin-inline: 0; }
h1 { font-size: 2em; margin-block: 0.67em; margin-inline: 0; font-weight: bold; }
h2 { font-size: 1.5em; margin-block: 0.83em; margin-inline: 0; font-weight: bold; }
h3 { font-size: 1.17em; margin-block: 1em; margin-inline: 0; font-weight: bold; }
h4 { margin-block: 1.33em; margin-inline: 0; font-weight: bold; }
h5 { font-size: 0.83em; margin-block: 1.67em; margin-inline: 0; font-weight: bold; }
h6 { font-size: 0.67em; margin-block: 2.33em; margin-inline: 0; font-weight: bold; }
blockquote, figure { margin-block: 1em; margin-inline: 40px; }
dl { margin-block: 1em; margin-inline: 0; }
dd { margin-inline-start: 40px; }
ul, ol, menu, dir { margin-block: 1em; margin-inline: 0; padding-inline-start: 40px; }
ul { list-style-type: disc; }
ol { list-style-type: decimal; }
ul ul, ol ul { list-style-type: circle; }
ul ul ul, ol ul ul, ul ol ul, ol ol ul { list-style-type: square; }
dir dir, dir dl, dir menu, dir ol, dir ul, dl dir, dl dl, dl menu,
dl ol, dl ul, menu dir, menu dl, menu menu, menu ol, menu ul, ol dir,
ol dl, ol menu, ol ol, ol ul, ul dir, ul dl, ul menu, ul ol, ul ul { margin-block: 0; }
pre, xmp, listing, plaintext {
  font-family: monospace; white-space: pre; margin: 1em 0;
}
code, kbd, samp, tt { font-family: monospace; }
q::before { content: open-quote; }
q::after { content: close-quote; }
a:link { color: linktext; text-decoration-line: underline; cursor: pointer; }
svg a:link { color: inherit; text-decoration-line: none; }
bdi, output { unicode-bidi: isolate; }
bdo { unicode-bidi: isolate-override; }
b, strong { font-weight: bolder; }
i, em, cite, dfn, var, address { font-style: italic; }
u, ins { text-decoration-line: underline; }
s, strike, del { text-decoration-line: line-through; }
small { font-size: smaller; }
big { font-size: larger; }
sub { vertical-align: sub; font-size: smaller; }
sup { vertical-align: super; font-size: smaller; }
mark { background-color: yellow; color: black; }
abbr[title] { text-decoration-line: underline; }
hr { margin: 0.5em auto; border: 1px inset; color: gray; overflow: hidden; }
fieldset { margin: 0 2px; padding: 0.35em 0.75em 0.625em; border: 2px groove light-dark(#c0c0c0, #6b6b6b); min-inline-size: min-content; }
legend { padding: 0 2px; }
dialog { position: absolute; inset-inline: 0; width: fit-content; height: fit-content; margin: auto; border: solid; padding: 1em; background-color: canvas; color: canvastext; }
dialog:not([open]):not(:popover-open) { display: none; }
dialog:modal { position: fixed; overflow: auto; inset-block: 0; max-width: calc(100% - 6px - 2em); max-height: calc(100% - 6px - 2em); }
[popover] { position: fixed; inset: 0; width: fit-content; height: fit-content; margin: auto; border: solid; padding: 0.25em; overflow: auto; color: canvastext; background-color: canvas; }
[popover]:not(:popover-open):not(dialog[open]) { display: none; }
::backdrop { position: fixed; inset: 0; }
dialog::backdrop { background: rgba(0, 0, 0, 0.1); }
input::placeholder, textarea::placeholder { color: #757575; pointer-events: none !important; }
:popover-open::backdrop { pointer-events: none !important; background-color: transparent; }
img { display: inline; }
img, video, canvas { overflow: clip; }
svg, canvas, video, audio, iframe { display: inline-block; }
iframe { border: 2px inset; }
svg:not(:root) { overflow: hidden; }
button, input, select, textarea {
  display: inline-block;
  font-family: Arial;
  font-size: 13.3333px;
  font-weight: 400;
  font-style: normal;
  line-height: normal;
  letter-spacing: normal;
  word-spacing: normal;
  text-transform: none;
  text-indent: 0;
  color: fieldtext;
  cursor: text;
}
button, select { cursor: default; text-align: center; }
button { padding-block: 1px; padding-inline: 6px; border: 2px outset light-dark(#767676, #6b6b6b); background-color: buttonface; }
input, textarea, select { padding: 1px 2px; border: 1px solid light-dark(#767676, #858585); background-color: field; }
input { border: 2px inset light-dark(#767676, #858585); }
input[type="hidden"] { display: none; }
input[type="checkbox"], input[type="radio"] { padding: 0; border: none; }
input[type="checkbox"] { margin: 3px 3px 3px 4px; }
input[type="radio"] { margin: 3px 3px 0 5px; }
input[type="range"], input[type="file"], input[type="image"] { border: none; }
input[type="range" i] { margin: 2px; padding: 0; background-color: transparent; }
input[type="range" i]::-webkit-slider-runnable-track, input[type="range" i]::-webkit-slider-thumb { box-sizing: border-box; display: block; }
input[type="range" i]::-webkit-slider-thumb { appearance: auto; }
input[type="color"] { border: 1px solid light-dark(#767676, #858585); inline-size: 50px; block-size: 27px; }
input[type="file"], input[type="image"] { padding: 0; }
input:is([type="date"], [type="datetime-local"], [type="month"], [type="time"], [type="week"]) { font-family: monospace; padding: 0; padding-inline-start: 1px; }
input[type="submit"], input[type="button"], input[type="reset"] { background-color: buttonface; border: 2px outset light-dark(#767676, #6b6b6b); padding-block: 1px; padding-inline: 6px; text-align: center; cursor: default; }
img[align="left" i] { margin-right: 3px; }
img[align="right" i] { margin-left: 3px; }
select { padding: 0; background-color: buttonface; }
button, input, select, textarea, meter, progress { appearance: auto; }
progress, meter { display: inline-block; box-sizing: border-box; vertical-align: -0.2em; }
button, select, input[type="submit"], input[type="button"], input[type="reset"], input[type="search"], input[type="color"], input[type="checkbox"], input[type="radio"] { box-sizing: border-box; }
textarea { white-space: pre-wrap; font-family: monospace; padding: 2px; resize: auto; }
label { cursor: default; }
details > summary:first-of-type { display: list-item; list-style: disclosure-closed inside; cursor: default; }
details[open] > summary:first-of-type { list-style-type: disclosure-open; }
details:not([open]) > :not(summary:first-of-type) { display: none; }
[disabled] { color: light-dark(#6d6d6d, #8b8b8b); cursor: default; }
select:disabled { color: light-dark(#808080, #aaaaaa); border-color: rgba(118, 118, 118, 0.3); opacity: 0.7; }
button:disabled, input[type="submit"]:disabled, input[type="button"]:disabled, input[type="reset"]:disabled { color: light-dark(rgba(16, 16, 16, 0.3), rgba(255, 255, 255, 0.3)); background-color: light-dark(rgba(239, 239, 239, 0.3), rgba(107, 107, 107, 0.3)); border-color: light-dark(rgba(118, 118, 118, 0.3), rgba(107, 107, 107, 0.3)); }
input:disabled:not([type="submit"]):not([type="button"]):not([type="reset"]), textarea:disabled { color: light-dark(#545454, #aaaaaa); background-color: light-dark(rgba(239, 239, 239, 0.3), rgba(59, 59, 59, 0.3)); border-color: rgba(118, 118, 118, 0.3); }
:focus-visible { outline: auto 1px -webkit-focus-ring-color; }
input[type="checkbox" i]:focus-visible, input[type="radio" i]:focus-visible { outline-offset: 2px; }
a:any-link:focus-visible { outline-offset: 1px; }
:fullscreen { position: fixed !important; top: 0 !important; right: 0 !important; bottom: 0 !important; left: 0 !important; margin: 0 !important; box-sizing: border-box !important; min-width: 0 !important; max-width: none !important; min-height: 0 !important; max-height: none !important; width: 100% !important; height: 100% !important; z-index: 2147483647 !important; transform: none !important; background-color: black; }
''';

/// What browsers add for pages without a modern doctype: tables do not inherit
/// text settings from their surroundings.
const String quirksCss = '''
table { font-weight: initial; font-style: initial; font-size: initial; line-height: initial; white-space: initial; text-align: initial; }
form { margin-bottom: 1em; }
''';

/// The rules of [userAgentCss] that can reach an element of an SVG document
/// shown on its own, in the same order: the hidden elements, links, the
/// `svg` element, popovers, disabled and fullscreen elements. An SVG
/// document's engine is styled by this sheet alone, so an app that styles
/// only such documents leaves the page sheet out.
const String svgUserAgentCss = '''
head, link, meta, script, style, title, base, template, noscript, area,
datalist, param, [hidden] { display: none; }
a:link { color: linktext; text-decoration-line: underline; cursor: pointer; }
svg a:link { color: inherit; text-decoration-line: none; }
[popover] { position: fixed; inset: 0; width: fit-content; height: fit-content; margin: auto; border: solid; padding: 0.25em; overflow: auto; color: canvastext; background-color: canvas; }
[popover]:not(:popover-open):not(dialog[open]) { display: none; }
svg, canvas, video, audio, iframe { display: inline-block; }
svg:not(:root) { overflow: hidden; }
[disabled] { color: light-dark(#6d6d6d, #8b8b8b); cursor: default; }
:fullscreen { position: fixed !important; top: 0 !important; right: 0 !important; bottom: 0 !important; left: 0 !important; margin: 0 !important; box-sizing: border-box !important; min-width: 0 !important; max-width: none !important; min-height: 0 !important; max-height: none !important; width: 100% !important; height: 100% !important; z-index: 2147483647 !important; transform: none !important; background-color: black; }
''';
