"""Writes the "images" area of the comparison corpus (tool/corpus/images):
SVG documents that show bitmaps and other SVG documents through <image>,
<feImage>, patterns, masks, markers and <use>; and tool/corpus/images_document.

    python3 -I tool/make_image_cases.py

Needs Pillow. The cases under images/ name their pictures by data: URLs,
as Chrome draws an SVG shown by <img> only those; the cases under
images_document/ name files in its assets/ folder, which Chrome loads for an
SVG opened as a document (svg_chrome.mjs opens that group so).
"""
import base64
import gzip
import io
import os
from urllib.parse import quote

from PIL import Image

here = os.path.dirname(os.path.abspath(__file__))
out = os.path.join(here, 'corpus', 'images')
doc = os.path.join(here, 'corpus', 'images_document')
assets = os.path.join(doc, 'assets')
os.makedirs(out, exist_ok=True)
os.makedirs(assets, exist_ok=True)


def picture():
    """16 by 16: four coloured quarters and a white diagonal."""
    image = Image.new('RGB', (16, 16))
    for y in range(16):
        for x in range(16):
            colour = [(220, 40, 40), (40, 160, 60), (40, 80, 220), (240, 200, 30)][
                (y >= 8) * 2 + (x >= 8)]
            if x == y:
                colour = (255, 255, 255)
            image.putpixel((x, y), colour)
    return image


def encoded(image, fmt, **options):
    buffer = io.BytesIO()
    image.save(buffer, fmt, **options)
    return buffer.getvalue()


def gif_frames():
    first = picture()
    second = Image.new('RGB', (16, 16), (0, 0, 0))
    buffer = io.BytesIO()
    first.save(buffer, 'GIF', save_all=True, append_images=[second],
               duration=100, loop=0)
    return buffer.getvalue()


png = encoded(picture(), 'PNG')
jpeg = encoded(picture(), 'JPEG', quality=95)
webp = encoded(picture(), 'WEBP', lossless=True)
gif = gif_frames()


def data(mime, raw):
    return f'data:{mime};base64,{base64.b64encode(raw).decode()}'


inner_svg = ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20">'
             '<circle cx="10" cy="10" r="9" fill="#2a6" stroke="#036" '
             'stroke-width="2"/><rect x="6" y="6" width="8" height="8" '
             'fill="#fc0"/></svg>')
wide_svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20">'
            '<rect width="40" height="20" fill="#36c"/>'
            '<circle cx="10" cy="10" r="8" fill="#f80"/></svg>')
nested_svg = ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20">'
              f'<image width="20" height="20" href="{data("image/png", png)}"/>'
              '<circle cx="10" cy="10" r="4" fill="#000"/></svg>')
PNG = data('image/png', png)
SVG = data('image/svg+xml', inner_svg.encode())


def case(name, body, folder=out):
    text = ('<svg xmlns="http://www.w3.org/2000/svg" '
            'xmlns:xlink="http://www.w3.org/1999/xlink" width="100" '
            f'height="100" viewBox="0 0 100 100">\n{body}\n</svg>\n')
    with open(os.path.join(folder, f'{name}.svg'), 'w') as file:
        file.write(text)


whole = '<image x="10" y="10" width="80" height="80" href="{}"/>'
case('png', whole.format(PNG))
case('jpeg', whole.format(data('image/jpeg', jpeg)))
case('gif_first_frame', whole.format(data('image/gif', gif)))
case('webp', whole.format(data('image/webp', webp)))
case('png_no_mime', whole.format(data('', png).replace('data:;', 'data:;')))
case('png_xlink', '<image x="10" y="10" width="80" height="80" '
     f'xlink:href="{PNG}"/>')
case('svg_base64', whole.format(SVG))
case('svg_percent_encoded', whole.format(
    'data:image/svg+xml,' + quote(inner_svg, safe=' =:/,;')))
case('svgz', whole.format(data('image/svg+xml', gzip.compress(inner_svg.encode(), mtime=0))))
case('svg_with_size', whole.format(data('image/svg+xml', wide_svg.encode())))
case('svg_embeds_png', whole.format(data('image/svg+xml', nested_svg.encode())))
case('natural_size', f'<image x="10" y="10" href="{PNG}"/>'
     f'<image x="40" y="40" href="{data("image/svg+xml", wide_svg.encode())}"/>')
case('width_only', f'<image x="10" y="10" width="60" href="{data("image/svg+xml", wide_svg.encode())}"/>')
for aspect in ['none', 'xMinYMin meet', 'xMaxYMax meet', 'xMidYMid slice',
               'xMinYMax slice']:
    name = 'par_' + aspect.replace(' ', '_')
    case(name, f'<rect x="10" y="25" width="80" height="50" fill="#eee"/>'
         f'<image x="10" y="25" width="80" height="50" '
         f'preserveAspectRatio="{aspect}" href="{PNG}"/>')
    case(name + '_svg', f'<rect x="10" y="25" width="80" height="50" fill="#eee"/>'
         f'<image x="10" y="25" width="80" height="50" '
         f'preserveAspectRatio="{aspect}" href="{data("image/svg+xml", wide_svg.encode())}"/>')
case('pixelated', '<image x="10" y="10" width="80" height="80" '
     f'image-rendering="pixelated" href="{PNG}"/>')
case('optimize_speed', '<image x="10" y="10" width="80" height="80" '
     f'style="image-rendering: optimizeSpeed" href="{PNG}"/>')
case('opacity', '<rect x="30" y="30" width="40" height="40" fill="#000"/>'
     f'<image x="10" y="10" width="80" height="80" opacity="0.5" href="{PNG}"/>')
case('clip_path', '<clipPath id="c"><circle cx="50" cy="50" r="35"/></clipPath>'
     f'<image x="10" y="10" width="80" height="80" clip-path="url(#c)" href="{PNG}"/>')
case('mask_on_image', '<linearGradient id="g"><stop offset="0" stop-color="#fff"/>'
     '<stop offset="1" stop-color="#000"/></linearGradient>'
     '<mask id="m"><rect width="100" height="100" fill="url(#g)"/></mask>'
     f'<image x="10" y="10" width="80" height="80" mask="url(#m)" href="{PNG}"/>')
case('filter_on_image', '<filter id="f"><feGaussianBlur stdDeviation="2"/></filter>'
     f'<image x="10" y="10" width="80" height="80" filter="url(#f)" href="{PNG}"/>')
case('transformed', f'<image x="20" y="20" width="60" height="60" '
     f'transform="rotate(20 50 50)" href="{PNG}"/>')
case('in_pattern', '<pattern id="p" width="25" height="25" patternUnits="userSpaceOnUse">'
     f'<image width="25" height="25" href="{PNG}"/></pattern>'
     '<circle cx="50" cy="50" r="45" fill="url(#p)"/>')
case('as_mask', f'<mask id="m"><image width="100" height="100" href="{SVG}"/></mask>'
     '<rect width="100" height="100" fill="#83c" mask="url(#m)"/>')
case('through_use', f'<defs><image id="i" width="40" height="40" href="{PNG}"/></defs>'
     '<use href="#i" x="5" y="5"/><use href="#i" x="55" y="55" transform="rotate(10 75 75)"/>')
case('in_marker', '<marker id="k" markerWidth="20" markerHeight="20" refX="10" refY="10" '
     f'markerUnits="userSpaceOnUse"><image width="20" height="20" href="{SVG}"/></marker>'
     '<polyline points="15,15 50,80 85,15" fill="none" stroke="#999" stroke-width="2" '
     'marker-start="url(#k)" marker-mid="url(#k)" marker-end="url(#k)"/>')
case('fe_image_picture', '<filter id="f" x="0" y="0" width="1" height="1">'
     f'<feImage href="{PNG}" preserveAspectRatio="none"/></filter>'
     '<rect x="10" y="20" width="80" height="60" filter="url(#f)"/>')
case('fe_image_element', '<defs><circle id="c" cx="20" cy="20" r="15" fill="#2a6"/></defs>'
     '<filter id="f"><feImage href="#c"/><feOffset dx="5" dy="5"/></filter>'
     '<rect x="20" y="20" width="60" height="60" fill="#c33" filter="url(#f)"/>')
case('external_blocked_in_img', '<rect x="10" y="10" width="80" height="80" fill="#ddd"/>'
     '<image x="10" y="10" width="80" height="80" href="../images_document/assets/picture.png"/>')

# Files the document cases name, beside them.
with open(os.path.join(assets, 'picture.png'), 'wb') as file:
    file.write(png)
with open(os.path.join(assets, 'picture.jpg'), 'wb') as file:
    file.write(jpeg)
with open(os.path.join(assets, 'shape.svg'), 'w') as file:
    file.write(inner_svg)
with open(os.path.join(assets, 'loads_more.svg'), 'w') as file:
    # Shown as an image, it does not load the picture it names.
    file.write('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20">'
               '<rect width="20" height="20" fill="#9cf"/>'
               '<image width="20" height="20" href="picture.png"/></svg>')
case('external_png', whole.format('assets/picture.png'), doc)
case('external_jpeg', whole.format('assets/picture.jpg'), doc)
case('external_svg', whole.format('assets/shape.svg'), doc)
case('external_svg_loads_nothing_more', whole.format('assets/loads_more.svg'), doc)
case('external_missing', '<rect x="10" y="10" width="80" height="80" fill="#ddd"/>'
     + whole.format('assets/missing.png'), doc)
case('external_fe_image', '<filter id="f" x="0" y="0" width="1" height="1">'
     '<feImage href="assets/picture.png" preserveAspectRatio="none"/></filter>'
     '<rect x="10" y="20" width="80" height="60" filter="url(#f)"/>', doc)
