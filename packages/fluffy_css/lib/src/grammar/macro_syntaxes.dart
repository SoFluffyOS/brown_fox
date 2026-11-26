/// The named pieces the property definitions are built from, as the
/// specifications write them.
///
/// They are kept as two tables, as the property definitions are.
const Map<String, String> macroSyntaxes = {
  ...drawingMacroSyntaxes,
  ...layoutMacroSyntaxes,
};

/// The pieces of [macroSyntaxes] [drawingPropertySyntaxes] are built from.
const Map<String, String> drawingMacroSyntaxes = {
  'number-percentage': '<number> | <percentage>',
  'nonneg-number-percentage': '<number [0,inf]> | <percentage [0,inf]>',
  'position':
      '[ left | center | right | top | bottom | <length-percentage> ] | '
      '[ left | center | right | <length-percentage> ] '
      '[ top | center | bottom | <length-percentage> ] | '
      '[ center | [ left | right ] <length-percentage>? ] && '
      '[ center | [ top | bottom ] <length-percentage>? ]',
  'visual-box': 'border-box | padding-box | content-box',
  'shape-box': 'margin-box | border-box | padding-box | content-box',
  'geometry-box': '<shape-box> | fill-box | stroke-box | view-box',
  'bg-size': '[ <length-percentage [0,inf]> | auto ]{1,2} | cover | contain',
  'repeat-style':
      'repeat-x | repeat-y | [ repeat | space | round | no-repeat ]{1,2}',
  'bg-clip': '<visual-box> | border-area | text',
  'attachment': 'scroll | fixed | local',
  'blend-mode':
      'normal | multiply | screen | overlay | darken | lighten | color-dodge | '
      'color-burn | hard-light | soft-light | difference | exclusion | hue | '
      'saturation | color | luminosity',
  'image':
      '<url> | <linear-gradient> | <radial-gradient> | <conic-gradient> | '
      '<image-set> | <legacy-image> | paint( <any>+ )',
  'image-set':
      'image-set( [ [ <url> | <string> | <linear-gradient> | '
      '<radial-gradient> | <conic-gradient> ] [ <resolution> || type( <string> ) ]? ]# )',
  'color-space':
      'srgb | srgb-linear | display-p3 | display-p3-linear | a98-rgb | '
      'prophoto-rgb | rec2020 | lab | oklab | xyz | xyz-d50 | xyz-d65',
  'hue-space': 'hsl | hwb | lch | oklch',
  'interpolation':
      'in [ <color-space> | <hue-space> [ [ shorter | longer | increasing | '
      'decreasing ] hue ]? ]',
  'linear-color-stop': '<color> <length-percentage>{0,2}',
  'angular-color-stop': '<color> [ <angle> | <percentage> | <zero> ]{0,2}',
  'gradient-side-or-angle':
      '<angle> | <zero> | to [ [ left | right ] || [ top | bottom ] ]',
  'radial-extent':
      '[ circle | ellipse ] || [ closest-side | closest-corner | farthest-side | '
      'farthest-corner | <length [0,inf]> | <length-percentage [0,inf]>{2} ]',
  'color-stops':
      '<linear-color-stop> [ , [ <length-percentage> , ]? <linear-color-stop> ]*',
  'linear-gradient':
      'linear-gradient( [ [ <gradient-side-or-angle> || <interpolation> ] , ]? '
      '<color-stops> ) | repeating-linear-gradient( [ [ <gradient-side-or-angle> '
      '|| <interpolation> ] , ]? <color-stops> )',
  'radial-gradient':
      'radial-gradient( [ [ <radial-extent>? [ at <position> ]? || '
      '<interpolation> ] , ]? <color-stops> ) | repeating-radial-gradient( '
      '[ [ <radial-extent>? [ at <position> ]? || <interpolation> ] , ]? '
      '<color-stops> )',
  'conic-gradient':
      'conic-gradient( [ [ [ from [ <angle> | <zero> ] ]? [ at <position> ]? || '
      '<interpolation> ] , ]? <angular-color-stop> [ , [ [ <angle> | '
      '<percentage> | <zero> ] , ]? <angular-color-stop> ]* )'
      ' | repeating-conic-gradient( [ [ [ from [ <angle> | <zero> ] ]? [ at <position> ]? || '
      '<interpolation> ] , ]? <angular-color-stop> [ , [ [ <angle> | '
      '<percentage> | <zero> ] , ]? <angular-color-stop> ]* )',
  'bg-image': 'none | <image>',
  'transform-function':
      'matrix( <number>#{6} ) | matrix3d( <number>#{16} ) | '
      'translate( <length-percentage> [ , <length-percentage> ]? ) | '
      'translateX( <length-percentage> ) | translateY( <length-percentage> ) | '
      'translateZ( <length> ) | '
      'translate3d( <length-percentage> , <length-percentage> , <length> ) | '
      'scale( <number-percentage> [ , <number-percentage> ]? ) | '
      'scaleX( <number-percentage> ) | scaleY( <number-percentage> ) | '
      'scaleZ( <number-percentage> ) | '
      'scale3d( <number-percentage> , <number-percentage> , <number-percentage> ) | '
      'rotate( <angle> | <zero> ) | rotateX( <angle> | <zero> ) | '
      'rotateY( <angle> | <zero> ) | rotateZ( <angle> | <zero> ) | '
      'rotate3d( <number> , <number> , <number> , <angle> | <zero> ) | '
      'skew( [ <angle> | <zero> ] [ , [ <angle> | <zero> ] ]? ) | '
      'skewX( <angle> | <zero> ) | skewY( <angle> | <zero> ) | '
      'perspective( <length [0,inf]> | none )',
  'radial-size': '<length-percentage [0,inf]> | closest-side | farthest-side',
  'fill-rule': 'nonzero | evenodd',
  'basic-shape':
      'inset( <length-percentage>{1,4} [ round <any>+ ]? ) | '
      'circle( <radial-size>? [ at <position> ]? ) | '
      'ellipse( [ <radial-size> <radial-size> ]? [ at <position> ]? ) | '
      'polygon( [ <fill-rule> , ]? [ <length-percentage> <length-percentage> ]# ) | '
      'path( [ <fill-rule> , ]? <string> ) | rect( <any>+ ) | xywh( <any>+ ) | '
      'shape( <any>+ )',
  'filter-function':
      'blur( <length [0,inf]>? ) | brightness( <nonneg-number-percentage>? ) | '
      'contrast( <nonneg-number-percentage>? ) | '
      'drop-shadow( [ <color>? && <length>{2,3} ] ) | '
      'grayscale( <nonneg-number-percentage>? ) | '
      'hue-rotate( [ <angle> | <zero> ]? ) | '
      'invert( <nonneg-number-percentage>? ) | '
      'opacity( <nonneg-number-percentage>? ) | '
      'saturate( <nonneg-number-percentage>? ) | '
      'sepia( <nonneg-number-percentage>? )',
  'filter-value': '<filter-function> | <url>',
  'text-shadow-item': '<color>? && [ <length>{2} <length [0,inf]>? ]',
  'mask-reference': 'none | <image>',
  'font-size-value':
      'xx-small | x-small | small | medium | large | x-large | xx-large | '
      'xxx-large | larger | smaller | math | <length-percentage [0,inf]>',
  'line-height-value':
      'normal | <number [0,inf]> | <length-percentage [0,inf]>',
  'font-families': '[ <string> | <custom-ident>+ ]#',
  'webkit-mask-layer':
      '<mask-reference> || <position> [ / <bg-size> ]? || <repeat-style> || '
      '[ <visual-box> | border | padding | content | text ] || '
      '[ <visual-box> | border | padding | content | text | no-clip ] || '
      '[ add | subtract | intersect | exclude ] || '
      '[ alpha | luminance | match-source ]',
  'paint':
      'none | <color> | <url> [ none | <color> ]? | context-fill | context-stroke',
  'coord-box': '<visual-box> | fill-box | stroke-box | view-box',
  'mask-layer':
      '<mask-reference> || <position> [ / <bg-size> ]? || <repeat-style> || '
      '<coord-box> || [ <coord-box> | no-clip ] || '
      '[ add | subtract | intersect | exclude ] || [ alpha | luminance | match-source ]',
  'bg-layer':
      '<bg-image> || <position> [ / <bg-size> ]? || <repeat-style> || '
      '<attachment> || <visual-box> || <bg-clip>',
  'final-bg-layer':
      '<bg-image> || <position> [ / <bg-size> ]? || <repeat-style> || '
      '<attachment> || <visual-box> || <bg-clip> || <color>',
  'dash-item': '<length-percentage [0,inf]> | <number [0,inf]>',
  'decoration-line':
      'none | [ underline || overline || line-through || blink ] | '
      'spelling-error | grammar-error',
  'position-3d':
      '[ left | center | right | top | bottom | <length-percentage> ] | '
      '[ left | center | right | <length-percentage> ] '
      '[ top | center | bottom | <length-percentage> ] <length>? | '
      '[ [ center | left | right ] && [ center | top | bottom ] ] <length>?',
};

/// The pieces of [macroSyntaxes] only [layoutPropertySyntaxes] are built
/// from.
const Map<String, String> layoutMacroSyntaxes = {
  'easing-function':
      'linear | ease | ease-in | ease-out | ease-in-out | step-start | '
      'step-end | cubic-bezier( <number [0,1]> , <number> , <number [0,1]> , '
      '<number> ) | steps( <integer [1,inf]> [ , [ jump-start | jump-end | '
      'jump-both | start | end ] ]? ) | steps( <integer [2,inf]> , jump-none ) | linear( [ <number> && '
      '<percentage>{0,2} ]# )',
  'keyframes-name': '<custom-ident> | <string>',
  'track-breadth':
      '<length-percentage [0,inf]> | <flex [0,inf]> | min-content | max-content | auto',
  'inflexible-breadth':
      '<length-percentage [0,inf]> | min-content | max-content | auto',
  'fixed-breadth': '<length-percentage [0,inf]>',
  'track-size':
      '<track-breadth> | minmax( <inflexible-breadth> , <track-breadth> ) | '
      'fit-content( <length-percentage [0,inf]> )',
  'fixed-size':
      '<fixed-breadth> | minmax( <fixed-breadth> , <track-breadth> ) | '
      'minmax( <inflexible-breadth> , <fixed-breadth> )',
  'track-repeat':
      'repeat( <integer [1,inf]> , [ <line-names>? <track-size> ]+ <line-names>? )',
  'auto-repeat':
      'repeat( [ auto-fill | auto-fit ] , [ <line-names>? <fixed-size> ]+ <line-names>? )',
  'track-list':
      '[ <line-names>? [ <track-size> | <track-repeat> | <auto-repeat> ] ]+ <line-names>?',
  'grid-line':
      'auto | <grid-ident> | [ <nonzero-integer> && <grid-ident>? ] | '
      '[ span && [ <integer [1,inf]> || <grid-ident> ] ]',
  'shadow-length': '<length>{2} [ <length [0,inf]> <length>? ]?',
  'shadow': '<color>? && [ <shadow-length> ] && inset?',
  'border-image-slice':
      '[ <number [0,inf]> | <percentage [0,inf]> ]{1,4} && fill?',
  'border-image-width':
      '[ <length-percentage [0,inf]> | <number [0,inf]> | auto ]{1,4}',
  'border-image-outset': '[ <length [0,inf]> | <number [0,inf]> ]{1,4}',
  'border-image-repeat': '[ stretch | repeat | round | space ]{1,2}',
  'border-image':
      '[ none | <image> ] || <border-image-slice> '
      '[ / <border-image-width> | / <border-image-width>? / <border-image-outset> ]? '
      '|| <border-image-repeat>',
  'line-width': 'thin | medium | thick | <length [0,inf]>',
  'line-style':
      'dotted | dashed | solid | double | groove | ridge | inset | outset',
  'single-animation':
      '[ auto | <time [0,inf]> ] || <easing-function> || <time> || '
      '[ infinite | <number [0,inf]> ] || '
      '[ normal | reverse | alternate | alternate-reverse ] || '
      '[ none | forwards | backwards | both ] || [ running | paused ] || '
      '[ none | <keyframes-name> ]',
  'single-transition':
      '[ none | all | <custom-ident> ] || <time [0,inf]> || <easing-function> || '
      '<time> || [ normal | allow-discrete ]',
  'listed-transition':
      '[ all | <ident-not-none> ] || <time [0,inf]> || <easing-function> || '
      '<time> || [ normal | allow-discrete ]',
  'counter-list': '[ <counter-name> <integer>? ]+ | none',
  'content-quote': 'open-quote | close-quote | no-open-quote | no-close-quote',
  'counter-style': '<custom-ident> | symbols( <any>+ )',
  'content-item':
      '<string> | <image> | counter( <custom-ident> [ , <counter-style> ]? ) | '
      'counters( <custom-ident> , <string> [ , <counter-style> ]? ) | '
      'attr( <any>+ ) | <content-quote>',
  'try-tactic': 'flip-block || flip-inline || flip-start',
  'position-area':
      'none | [ [ left | center | right | span-left | span-right | x-start | '
      'x-end | span-x-start | span-x-end | x-self-start | x-self-end | '
      'span-x-self-start | span-x-self-end | span-all ] || [ top | center | '
      'bottom | span-top | span-bottom | y-start | y-end | span-y-start | '
      'span-y-end | y-self-start | y-self-end | span-y-self-start | '
      'span-y-self-end | span-all ] | [ block-start | center | block-end | '
      'span-block-start | span-block-end | span-all ] || [ inline-start | '
      'center | inline-end | span-inline-start | span-inline-end | span-all ] '
      '| [ self-block-start | center | self-block-end | span-self-block-start '
      '| span-self-block-end | span-all ] || [ self-inline-start | center | '
      'self-inline-end | span-self-inline-start | span-self-inline-end | '
      'span-all ] | [ start | center | end | span-start | span-end | span-all ]'
      '{1,2} | [ self-start | center | self-end | span-self-start | '
      'span-self-end | span-all ]{1,2} ]',
  'list-style-type-value':
      'none | <custom-ident> | <string> | symbols( <any>+ )',
  'family-name': '<string> | <custom-ident>+',
  'generic-family': 'serif',
};
