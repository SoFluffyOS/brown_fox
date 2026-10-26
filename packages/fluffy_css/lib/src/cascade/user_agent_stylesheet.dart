/// The browser's default styles: block and inline display, margins, headings,
/// lists, links, form controls and the hidden head, and the dark colours a
/// browser uses for a page in `color-scheme: dark`, which apply while
/// `MediaEnvironment.darkDefaults` holds.
const String userAgentCss = '''
html { display: block; }
head, link, meta, script, style, title, base, template, noscript, area,
datalist, param, source, track, [hidden] { display: none; }
body { display: block; margin: 8px; }
address, article, aside, blockquote, center, details, dialog, dir, div, dd, dl,
dt, fieldset, figcaption, figure, footer, form, header, hgroup, main, menu, nav,
ol, p, pre, section, summary, ul, h1, h2, h3, h4, h5, h6, hr, legend,
caption { display: block; }
li { display: list-item; }
table { display: table; border-spacing: 2px; border-collapse: separate; }
thead, tbody, tfoot { display: contents; }
slot { display: contents; }
tr { display: table-row; }
td, th { display: table-cell; padding: 1px; vertical-align: inherit; }
tbody, thead, tfoot, tr { vertical-align: middle; }
th { font-weight: bold; text-align: center; }
caption { text-align: center; }
center { text-align: -webkit-center; }
p { margin: 1em 0; }
h1 { font-size: 2em; margin: 0.67em 0; font-weight: bold; }
h2 { font-size: 1.5em; margin: 0.83em 0; font-weight: bold; }
h3 { font-size: 1.17em; margin: 1em 0; font-weight: bold; }
h4 { margin: 1.33em 0; font-weight: bold; }
h5 { font-size: 0.83em; margin: 1.67em 0; font-weight: bold; }
h6 { font-size: 0.67em; margin: 2.33em 0; font-weight: bold; }
blockquote, figure { margin: 1em 40px; }
dl { margin: 1em 0; }
dd { margin-left: 40px; }
ul, ol, menu, dir { margin: 1em 0; padding-left: 40px; }
ul { list-style-type: disc; }
ol { list-style-type: decimal; }
ul ul, ol ul { list-style-type: circle; }
ul ul ul, ol ul ul, ul ol ul, ol ol ul { list-style-type: square; }
ul ul, ul ol, ol ul, ol ol { margin: 0; }
pre { font-family: Monaspace, monospace; white-space: pre; margin: 1em 0; }
code, kbd, samp, tt { font-family: Monaspace, monospace; }
a:link { color: #0000ee; text-decoration-line: underline; cursor: pointer; }
b, strong { font-weight: bold; }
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
fieldset { margin: 0 2px; padding: 0.35em 0.75em 0.625em; border: 1px solid #c0c0c0; }
legend { padding: 0 2px; }
dialog { position: absolute; left: 0; right: 0; width: fit-content; height: fit-content; margin: auto; border: 3px solid black; padding: 1em; background-color: white; color: black; }
dialog:not([open]) { display: none; }
img, svg, canvas, video, audio, iframe { display: inline-block; }
button, input, select, textarea {
  display: inline-block;
  font-family: sans-serif;
  font-size: 13.3333px;
  font-weight: 400;
  font-style: normal;
  line-height: normal;
  letter-spacing: normal;
  word-spacing: normal;
  text-transform: none;
  text-indent: 0;
  color: black;
  cursor: text;
}
button, select { cursor: default; text-align: center; }
button { padding: 1px 6px; border: 2px outset #767676; background-color: #efefef; border-radius: 3px; }
input, textarea, select { padding: 1px 2px; border: 1px solid #767676; background-color: white; }
input { border: 2px inset #767676; }
input[type="hidden"] { display: none; }
input[type="checkbox"], input[type="radio"] { width: 13px; height: 13px; padding: 0; border: none; }
input[type="checkbox"] { margin: 3px 3px 3px 4px; }
input[type="radio"] { margin: 3px 3px 0 5px; }
input[type="range"], input[type="file"], input[type="image"] { border: none; }
input[type="color"] { border: 1px solid #767676; }
input[type="submit"], input[type="button"], input[type="reset"] { background-color: #efefef; border: 2px outset #767676; border-radius: 3px; padding: 1px 6px; text-align: center; cursor: default; }
select { padding: 0; background-color: #efefef; line-height: normal !important; }
button, select, input[type="submit"], input[type="button"], input[type="reset"], input[type="search"], input[type="color"], input[type="checkbox"], input[type="radio"] { box-sizing: border-box; }
textarea { white-space: pre-wrap; font-family: Monaspace, monospace; padding: 2px; }
label { cursor: default; }
details > summary:first-of-type { display: list-item; list-style: disclosure-closed inside; cursor: default; }
details[open] > summary:first-of-type { list-style-type: disclosure-open; }
details:not([open]) > :not(summary) { display: none; }
[disabled] { color: #6d6d6d; cursor: default; }
select:disabled { color: #808080; border-color: rgba(118, 118, 118, 0.3); }
button:disabled, input[type="submit"]:disabled, input[type="button"]:disabled, input[type="reset"]:disabled { color: rgba(16, 16, 16, 0.3); background-color: rgba(239, 239, 239, 0.3); border-color: rgba(118, 118, 118, 0.3); }
input:disabled:not([type="submit"]):not([type="button"]):not([type="reset"]), textarea:disabled { color: #545454; background-color: rgba(239, 239, 239, 0.3); border-color: rgba(118, 118, 118, 0.3); }
@media (-fluffy-dark-defaults: on) {
html { color: #e8eaed; }
a:link { color: #9e9eff; }
fieldset { border-color: #6b6b6b; }
dialog { background-color: #1e1e1e; color: #e8eaed; border-color: #e8eaed; }
button, input, select, textarea { color: #e8eaed; }
button, input[type="submit"], input[type="button"], input[type="reset"] { background-color: #6b6b6b; border-color: #6b6b6b; }
input, textarea { background-color: #3b3b3b; border-color: #858585; }
select { background-color: #3b3b3b; border-color: #858585; }
input[type="color"] { border-color: #858585; }
[disabled] { color: #8b8b8b; }
select:disabled { color: #8b8b8b; border-color: rgba(133, 133, 133, 0.3); }
button:disabled, input[type="submit"]:disabled, input[type="button"]:disabled, input[type="reset"]:disabled { color: rgba(232, 234, 237, 0.3); background-color: rgba(107, 107, 107, 0.3); border-color: rgba(107, 107, 107, 0.3); }
input:disabled:not([type="submit"]):not([type="button"]):not([type="reset"]), textarea:disabled { color: #8b8b8b; background-color: rgba(59, 59, 59, 0.3); border-color: rgba(133, 133, 133, 0.3); }
}
''';

/// What browsers add for pages without a modern doctype: tables do not inherit
/// text settings from their surroundings.
const String quirksCss = '''
table { font-weight: initial; font-style: initial; font-size: initial; line-height: initial; white-space: initial; text-align: initial; }
''';
