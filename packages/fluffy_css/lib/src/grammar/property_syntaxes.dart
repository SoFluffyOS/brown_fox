/// What each property takes, as the specifications write it, for the
/// properties whose values the engine keeps as text and the shorthands made
/// of them. A value that is none of these is no value, and the declaration
/// is dropped so the cascade falls back to the one before it.
///
/// They are kept as two tables, [drawingPropertySyntaxes] and
/// [layoutPropertySyntaxes], so an app that checks only the first leaves the
/// second out.
const Map<String, String> propertySyntaxes = {
  ...drawingPropertySyntaxes,
  ...layoutPropertySyntaxes,
};

/// The definitions of [propertySyntaxes] for the properties SVG drawing
/// and text read, and of the properties they name.
const Map<String, String> drawingPropertySyntaxes = {
  'text-shadow': 'none | <text-shadow-item>#',
  'background-image': '<bg-image>#',
  'background-position': '<position>#',
  'background-size': '<bg-size>#',
  'background-repeat': '<repeat-style>#',
  'background-clip': '<bg-clip>#',
  'background-origin': '<visual-box>#',
  'background-blend-mode': '<blend-mode>#',
  'mix-blend-mode': '<blend-mode> | plus-lighter',
  'background': '<bg-layer>#? , <final-bg-layer> | <final-bg-layer>',
  'mask-image': '<mask-reference>#',
  'mask-position': '<position>#',
  'mask-size': '<bg-size>#',
  'mask-repeat': '<repeat-style>#',
  'mask': '<mask-layer>#',
  'transform': 'none | <transform-function>+',
  'transform-origin': '<position-3d>',
  'translate': 'none | <length-percentage> [ <length-percentage> <length>? ]?',
  'rotate': 'none | <angle> | [ x | y | z | <number>{3} ] && <angle>',
  'scale': 'none | [ <number> | <percentage> ]{1,3}',
  'filter': 'none | <filter-value>+',
  'clip-path':
      'none | <url> | [ <basic-shape> || <geometry-box> ] | <geometry-box>',
  'stroke-dasharray': 'none | <dash-item> [ ,? <dash-item> ]*',
  'isolation': 'auto | isolate',
  'text-decoration-line': '<decoration-line>',
  'text-decoration':
      '<decoration-line> || [ solid | double | dotted | dashed | wavy ] || '
      '<color> || [ auto | from-font | <length-percentage> ]',
  'font-variant':
      'normal | none | [ [ common-ligatures | no-common-ligatures ] || '
      '[ discretionary-ligatures | no-discretionary-ligatures ] || '
      '[ historical-ligatures | no-historical-ligatures ] || '
      '[ contextual | no-contextual ] || [ small-caps | all-small-caps | '
      'petite-caps | all-petite-caps | unicase | titling-caps ] || '
      '[ lining-nums | oldstyle-nums ] || [ proportional-nums | tabular-nums ] || '
      '[ diagonal-fractions | stacked-fractions ] || ordinal || slashed-zero || '
      '[ jis78 | jis83 | jis90 | jis04 | simplified | traditional ] || '
      '[ full-width | proportional-width ] || ruby || [ sub | super ] || '
      '[ text | emoji | unicode ] || historical-forms || stylistic( <ident> ) || styleset( <ident># ) || '
      'character-variant( <ident># ) || swash( <ident> ) || '
      'ornaments( <ident> ) || annotation( <ident> ) ]',
  'font-kerning': 'auto | normal | none',
  'mask-origin': '<coord-box>#',
  'mask-clip': '[ <coord-box> | no-clip ]#',
  'mask-composite': '[ add | subtract | intersect | exclude ]#',
  'font-synthesis': 'none | [ weight || style || small-caps || position ]',
  'font-variant-ligatures':
      'normal | none | [ [ common-ligatures | no-common-ligatures ] || '
      '[ discretionary-ligatures | no-discretionary-ligatures ] || '
      '[ historical-ligatures | no-historical-ligatures ] || '
      '[ contextual | no-contextual ] ]',
  'font-variant-numeric':
      'normal | [ [ lining-nums | oldstyle-nums ] || '
      '[ proportional-nums | tabular-nums ] || '
      '[ diagonal-fractions | stacked-fractions ] || ordinal || slashed-zero ]',
  'font-family': '[ <string> | <custom-ident>+ ]#',
  'color-scheme': 'normal | [ light | dark | <scheme-ident> ]+ && only?',
  'font':
      '[ [ [ normal | italic | oblique <angle>? ] || [ normal | small-caps ] || '
      '[ normal | bold | bolder | lighter | <number [1,1000]> ] || '
      '[ normal | ultra-condensed | extra-condensed | condensed | '
      'semi-condensed | semi-expanded | expanded | extra-expanded | '
      'ultra-expanded ] ]? <font-size-value> [ / <line-height-value> ]? '
      '<font-families> ] | caption | icon | menu | message-box | small-caption '
      '| status-bar | -webkit-small-control | -webkit-mini-control | '
      '-webkit-control',
  '-webkit-mask': '<webkit-mask-layer>#',
  'tab-size': '<number [0,inf]> | <length [0,inf]>',
  'stroke-width': '<length-percentage [0,inf]> | <number [0,inf]>',
  'stroke-miterlimit': '<number [0,inf]>',
  'fill': '<paint>',
  'stroke': '<paint>',
  'opacity': '<number> | <percentage>',
  'fill-opacity': '<number> | <percentage>',
  'stroke-opacity': '<number> | <percentage>',
  'stop-opacity': '<number> | <percentage>',
  'font-weight': 'normal | bold | bolder | lighter | <number [1,1000]>',
  'line-height': 'normal | <number [0,inf]> | <length-percentage [0,inf]>',
};

/// The definitions of [propertySyntaxes] for the properties only box
/// layout, scrolling and animation read.
const Map<String, String> layoutPropertySyntaxes = {
  'grid-template-columns':
      'none | <track-list> | subgrid [ <line-names> | repeat( <any>+ ) ]*',
  'grid-template-rows':
      'none | <track-list> | subgrid [ <line-names> | repeat( <any>+ ) ]*',
  'grid-template-areas': 'none | <nonempty-string>+',
  'grid-auto-columns': '<track-size>+',
  'grid-auto-rows': '<track-size>+',
  'grid-auto-flow': '[ row | column ] || dense',
  'grid-column-start': '<grid-line>',
  'grid-column-end': '<grid-line>',
  'grid-row-start': '<grid-line>',
  'grid-row-end': '<grid-line>',
  'grid-column': '<grid-line> [ / <grid-line> ]?',
  'grid-row': '<grid-line> [ / <grid-line> ]?',
  'grid-area': '<grid-line> [ / <grid-line> ]{0,3}',
  'grid':
      "<'grid-template'> | <'grid-template-rows'> / [ auto-flow && dense? ] "
      "<'grid-auto-columns'>? | [ auto-flow && dense? ] <'grid-auto-rows'>? / "
      "<'grid-template-columns'>",
  'grid-template':
      "none | [ <'grid-template-rows'> / <'grid-template-columns'> ] | "
      '[ <line-names>? <string> <track-size>? <line-names>? ]+ '
      '[ / <track-list> ]?',
  'box-shadow': 'none | <shadow>#',
  'list-style-image': '<image> | none',
  'contain-intrinsic-size': '[ none | <length [0,inf]> ]{1,2}',
  'contain-intrinsic-width': 'none | <length [0,inf]>',
  'contain-intrinsic-height': 'none | <length [0,inf]>',
  'border-image': '<border-image>',
  'perspective-origin': '<position>',
  'perspective': 'none | <length [0,inf]>',
  'backdrop-filter': 'none | <filter-value>+',
  'clip':
      'auto | rect( [ <length> | auto ]#{4} ) | rect( [ <length> | auto ]{4} )',
  'object-position': '<position>',
  'aspect-ratio': 'auto || [ <number [0,inf]> [ / <number [0,inf]> ]? ]',
  'animation-name': '[ none | <keyframes-name> ]#',
  'animation-duration': '[ auto | <time [0,inf]> ]#',
  'animation-delay': '<time>#',
  'animation-timing-function': '<easing-function>#',
  'animation-iteration-count': '[ infinite | <number [0,inf]> ]#',
  'animation-direction':
      '[ normal | reverse | alternate | alternate-reverse ]#',
  'animation-fill-mode': '[ none | forwards | backwards | both ]#',
  'animation-play-state': '[ running | paused ]#',
  'animation': '<single-animation>#',
  'transition-property': 'none | [ all | <ident-not-none> ]#',
  'transition-duration': '<time [0,inf]>#',
  'transition-delay': '<time>#',
  'transition-timing-function': '<easing-function>#',
  'transition':
      '<single-transition> | <listed-transition> [ , <listed-transition> ]+',
  'content':
      'normal | none | [ <content-item> ]+ [ / [ <string> | counter( <any>+ ) | '
      'attr( <any>+ ) ]+ ]?',
  'counter-reset': '<counter-list>',
  'counter-increment': '<counter-list>',
  'counter-set': '<counter-list>',
  'contain':
      'none | strict | content | [ [ size | inline-size ] || layout || style || paint ]',
  'will-change': 'auto | [ scroll-position | contents | <will-change-ident> ]#',
  'anchor-name': 'none | <dashed-ident>#',
  'position-anchor': 'auto | normal | none | <dashed-ident>',
  'position-area': '<position-area>',
  'position-try-fallbacks':
      'none | [ [ <dashed-ident> || <try-tactic> ] | <position-area> ]#',
  'position-try-order':
      'normal | [ most-width | most-height | most-block-size | most-inline-size ]',
  'position-visibility': 'always | [ anchors-visible || no-overflow ]',
  'position-try':
      '[ normal | most-width | most-height | most-block-size | most-inline-size ]? '
      '[ none | [ [ <dashed-ident> || <try-tactic> ] | <position-area> ]# ]',
  'container-name': 'none | <container-ident>+',
  'list-style':
      '[ inside | outside ] || [ none | <image> ] || <list-style-type-value>',
  'container':
      'none | <container-ident>+ [ / [ normal | [ [ size | inline-size ] || '
      'scroll-state ] ] ]? | <container-ident>+ [ / [ normal | [ [ size | '
      'inline-size ] || scroll-state ] ] ]?',
  'column-width': 'auto | <length [0,inf]>',
  'column-count': 'auto | <integer [1,inf]>',
  'columns':
      '[ [ auto | <length [0,inf]> ] || [ auto | <integer [1,inf]> ] ] '
      '[ / [ auto | <length [0,inf]> ] ]?',
  'border-spacing': '<length [0,inf]>{1,2}',
  'outline-offset': '<length>',
  'outline-width': '<line-width>',
  'outline-style': '[ auto | none | <line-style> ]',
  'outline': '[ <color> || [ auto | none | <line-style> ] || <line-width> ]',
  'border-width': '<line-width>{1,4}',
  'border-top-width': '<line-width>',
  'border-right-width': '<line-width>',
  'border-bottom-width': '<line-width>',
  'border-left-width': '<line-width>',
  'border': '<line-width> || [ none | hidden | <line-style> ] || <color>',
  'border-top': '<line-width> || [ none | hidden | <line-style> ] || <color>',
  'border-right': '<line-width> || [ none | hidden | <line-style> ] || <color>',
  'border-bottom':
      '<line-width> || [ none | hidden | <line-style> ] || <color>',
  'border-left': '<line-width> || [ none | hidden | <line-style> ] || <color>',
  'border-radius':
      '<length-percentage [0,inf]>{1,4} [ / <length-percentage [0,inf]>{1,4} ]?',
  'user-select': 'auto | text | none | all',
  'resize': 'none | both | horizontal | vertical | block | inline | auto',
  'z-index': 'auto | <integer>',
  'order': '<integer>',
  'flex-grow': '<number [0,inf]>',
  'flex-shrink': '<number [0,inf]>',
  'orphans': '<integer [1,inf]>',
  'widows': '<integer [1,inf]>',
};
