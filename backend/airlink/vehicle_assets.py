"""Validate self-contained glTF bundles and optimize transparent fallback icons."""
import base64
import io
import json
import mimetypes
import struct
from pathlib import PurePosixPath
from urllib.parse import unquote

from fastapi import HTTPException
from PIL import Image, UnidentifiedImageError

MAX_UPLOAD_BYTES = 30 * 1024 * 1024
MAX_IMAGE_PIXELS = 16_777_216
SLOTS = ('model_3d', 'map_icon', 'front', 'rear', 'side', 'top', 'roof_sign')


def refuse(message):
    raise HTTPException(422, message)


def clean_filename(name):
    name = unquote(name or '')
    if not name or len(name) > 180 or '\\' in name or ':' in name or '?' in name or '#' in name or '%' in name:
        refuse('Use ordinary file names without URLs or special path characters.')
    path = PurePosixPath(name)
    if path.is_absolute() or any(part in ('.', '..', '') for part in name.split('/')) or any(ord(c) < 32 for c in name):
        refuse('Invalid asset file path.')
    return str(path)


def _image(content, transparent=False, maximum=2048):
    try:
        image = Image.open(io.BytesIO(content))
        if image.format not in ('PNG', 'WEBP', 'JPEG'):
            refuse('Use PNG or WebP images.')
        width, height = image.size
        if width < 8 or height < 8 or width * height > MAX_IMAGE_PIXELS:
            refuse('Images must be at least 8 pixels and no more than 16 megapixels.')
        image.load()
        image = image.convert('RGBA')
        if transparent and image.getchannel('A').getextrema()[0] == 255:
            refuse('Map icons need a transparent PNG or WebP background.')
        image.thumbnail((maximum, maximum), Image.Resampling.LANCZOS)
        png, webp = io.BytesIO(), io.BytesIO()
        image.save(png, format='PNG', optimize=True)
        image.save(webp, format='WEBP', lossless=True, method=4)
        return image.size, png.getvalue(), webp.getvalue()
    except (UnidentifiedImageError, OSError, Image.DecompressionBombError) as error:
        raise HTTPException(422, 'This image could not be read.') from error


def _texture(content, mime):
    if mime == 'image/ktx2':
        if len(content) < 48 or content[:12] != b'\xabKTX 20\xbb\r\n\x1a\n':
            refuse('Invalid KTX2 texture.')
        width, height, depth, layers, faces = struct.unpack_from('<5I', content, 20)
        if width < 1 or height < 1 or width * height > MAX_IMAGE_PIXELS or depth > 1 or layers > 1 or faces != 1:
            refuse('Use a 2D KTX2 texture no larger than 16 megapixels.')
    else:
        _image(content)


def validate_assets(slot, files):
    """Return immutable files and rendering metadata; no external glTF URLs survive."""
    if slot not in SLOTS:
        refuse('Unknown vehicle asset slot.')
    if not files or len(files) > 32 or sum(len(content) for _, content in files) > MAX_UPLOAD_BYTES:
        refuse('Upload up to 32 files, totaling no more than 30 MB.')
    named = {}
    for filename, content in files:
        name = clean_filename(filename)
        if name in named:
            refuse('Each file in a model bundle needs a different name.')
        named[name] = content
    if slot != 'model_3d':
        if len(named) != 1 or PurePosixPath(next(iter(named))).suffix.lower() not in ('.png', '.webp'):
            refuse('Choose one PNG or WebP image for this slot.')
        size, png, webp = _image(next(iter(named.values())), transparent=slot == 'map_icon',
                                 maximum=256 if slot == 'map_icon' else 2048)
        return [('image.png', png, 'image/png'), ('image.webp', webp, 'image/webp')], {
            'entry': 'image.png', 'webp': 'image.webp', 'width': size[0], 'height': size[1], 'materials': []}
    mains = [name for name in named if PurePosixPath(name).suffix.lower() in ('.glb', '.gltf')]
    if len(mains) != 1:
        refuse('Choose one GLB or glTF model, with its referenced buffers and textures.')
    main = mains[0]
    binary_chunks = []
    try:
        if main.lower().endswith('.glb'):
            content = named[main]
            magic, version, length = struct.unpack_from('<4sII', content)
            if magic != b'glTF' or version != 2 or length != len(content):
                refuse('Use a valid glTF 2.0 GLB file.')
            offset, document = 12, None
            while offset < length:
                size, kind = struct.unpack_from('<II', content, offset)
                offset += 8
                chunk = content[offset:offset + size]
                if len(chunk) != size or size % 4:
                    refuse('The GLB file has a truncated or invalid chunk.')
                offset += size
                if kind == 0x4E4F534A and document is None:
                    document = json.loads(chunk.decode('utf-8').rstrip('\0 '))
                else:
                    binary_chunks.append((kind, chunk))
            if document is None:
                refuse('The GLB file has no scene description.')
        else:
            document = json.loads(named[main].decode('utf-8'))
        if not isinstance(document, dict) or document.get('asset', {}).get('version') != '2.0':
            refuse('Use a glTF 2.0 model.')
        if len(document.get('materials', [])) > 256 or len(document.get('nodes', [])) > 10000:
            refuse('This model is too complex for a live mobile map.')
        referenced = set()
        for section in ('buffers', 'images'):
            for resource in document.get(section, []):
                uri = resource.get('uri')
                if not uri:
                    continue
                if uri.startswith('data:'):
                    header, encoded = uri.split(',', 1)
                    allowed = ('data:application/octet-stream;base64', 'data:application/gltf-buffer;base64',
                               'data:image/png;base64', 'data:image/jpeg;base64', 'data:image/webp;base64')
                    if header not in allowed:
                        refuse('Embedded glTF resources must be binary buffers or bitmap textures.')
                    decoded = base64.b64decode(encoded, validate=True)
                    if len(decoded) > MAX_UPLOAD_BYTES:
                        refuse('An embedded resource is too large.')
                    if section == 'images':
                        if not header.startswith('data:image/'):
                            refuse('Embedded textures must be PNG, JPEG or WebP images.')
                        _texture(decoded, header[5:].split(';')[0])
                    continue
                wanted = clean_filename(uri)
                candidates = [name for name in named if name == wanted or PurePosixPath(name).name == PurePosixPath(wanted).name]
                if len(candidates) != 1 or candidates[0] == main:
                    refuse(f'Include the referenced file: {wanted}')
                actual = candidates[0]
                suffix = PurePosixPath(actual).suffix.lower()
                if suffix not in ('.bin', '.png', '.webp', '.jpg', '.jpeg', '.ktx2'):
                    refuse('glTF companions must be buffers or bitmap textures.')
                if suffix in ('.png', '.webp', '.jpg', '.jpeg', '.ktx2'):
                    _texture(named[actual], 'image/ktx2' if suffix == '.ktx2' else 'image/png')
                resource['uri'] = actual
                referenced.add(actual)
        # GLB image buffer views are just as untrusted as separate image files.
        binary = next((chunk for kind, chunk in binary_chunks if kind == 0x004E4942), None)
        for image in document.get('images', []):
            if 'bufferView' not in image:
                continue
            view = document.get('bufferViews', [])[image['bufferView']]
            buffer = document.get('buffers', [])[view.get('buffer', 0)]
            uri = buffer.get('uri')
            content = binary if not uri else (base64.b64decode(uri.split(',', 1)[1], validate=True)
                                                if uri.startswith('data:') else named[uri])
            start, size = int(view.get('byteOffset', 0)), int(view['byteLength'])
            if content is None or start < 0 or size < 1 or start + size > len(content):
                refuse('An embedded image references an invalid buffer range.')
            _texture(content[start:start + size], image.get('mimeType', 'image/png'))
        triangles = 0
        accessors = document.get('accessors', [])
        for mesh in document.get('meshes', []):
            for primitive in mesh.get('primitives', []):
                accessor = primitive.get('indices', primitive.get('attributes', {}).get('POSITION'))
                if accessor is not None:
                    count = int(accessors[accessor].get('count', 0))
                    triangles += count // 3 if primitive.get('mode', 4) == 4 else count
        if triangles > 300000:
            refuse('Use an optimized model with no more than 300,000 triangles.')
        json_bytes = json.dumps(document, separators=(',', ':'), allow_nan=False).encode()
        if main.lower().endswith('.glb'):
            json_bytes += b' ' * (-len(json_bytes) % 4)
            chunks = [(0x4E4F534A, json_bytes)] + binary_chunks
            body = b''.join(struct.pack('<II', len(chunk), kind) + chunk for kind, chunk in chunks)
            data = struct.pack('<4sII', b'glTF', 2, len(body) + 12) + body
            entry, mime = 'model.glb', 'model/gltf-binary'
        else:
            data, entry, mime = json_bytes, 'model.gltf', 'model/gltf+json'
        result = [(entry, data, mime)]
        result += [(name, named[name], mimetypes.guess_type(name)[0] or 'application/octet-stream') for name in sorted(referenced)]
        return result, {'entry': entry, 'materials': [m.get('name', f'Material {i}') for i, m in enumerate(document.get('materials', []))],
                        'triangles': triangles}
    except (ValueError, TypeError, KeyError, IndexError, AttributeError, struct.error, UnicodeError) as error:
        raise HTTPException(422, 'This glTF model is malformed or missing a required resource.') from error
