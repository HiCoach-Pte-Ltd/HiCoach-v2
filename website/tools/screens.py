"""App screens shown on hicoach.app: add or replace one, and check they all line up.

Every screen on the website is a "slot" with a fixed name (coach-requests, student-book, ...).
The pages only ever point at /assets/screens/<slot>.webp, so replacing a screen never touches
the HTML: run `add` with the new image and the same slot name.

  python3 website/tools/screens.py add coach-requests ~/Downloads/requests.png \
      --source "iOS build 2.0 (TestFlight 412)" --alt "Lesson requests waiting for Accept or Decline"
  python3 website/tools/screens.py list
  python3 website/tools/screens.py check      (also run by website/test_site.py)

`add` takes any PNG, JPEG or WebP: a phone screenshot (status bar included is fine) or a
mockup export. It is resized to 750 px wide (the 2x size the site draws at) and saved as WebP.
Any height works: the site scrolls a tall screen inside the phone frame as the visitor scrolls.
The manifest website/screens.json records where each screen came from and its alt text, which
the pages must use word for word.
Needs Pillow: pip install pillow
"""
import argparse
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SITE = os.path.dirname(HERE)
PUBLIC = os.path.join(SITE, 'public')
SCREENS = os.path.join(PUBLIC, 'assets', 'screens')
MANIFEST = os.path.join(SITE, 'screens.json')
WIDTH = 750


def load():
    with open(MANIFEST, encoding='utf-8') as f:
        return json.load(f)


def save(data):
    with open(MANIFEST, 'w', encoding='utf-8') as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write('\n')


def add(slot, image, source, alt):
    from PIL import Image
    if not re.fullmatch(r'[a-z0-9]+(-[a-z0-9]+)*', slot):
        sys.exit(f'slot names are lower-case words joined by hyphens, not "{slot}"')
    img = Image.open(image).convert('RGB')
    img = img.resize((WIDTH, round(img.height * WIDTH / img.width)), Image.LANCZOS)
    os.makedirs(SCREENS, exist_ok=True)
    img.save(os.path.join(SCREENS, f'{slot}.webp'), 'WEBP', quality=84, method=6)
    data = load()
    entry = data['screens'].get(slot, {})
    entry['source'] = source or entry.get('source', '')
    entry['alt'] = alt or entry.get('alt', '')
    entry['size'] = [img.width, img.height]
    if not entry['alt']:
        sys.exit('a new slot needs --alt: what the screen shows, for screen readers')
    data['screens'][slot] = entry
    save(data)
    print(f'{slot}: {img.width}x{img.height} from {image}')


def problems():
    """Everything that does not line up between the manifest, the files and the pages."""
    data = load()
    out = []
    files = {f[:-5] for f in os.listdir(SCREENS) if f.endswith('.webp')}
    for slot in data['screens']:
        if slot not in files:
            out.append(f'{slot}: in screens.json but assets/screens/{slot}.webp is missing')
    for slot in files - set(data['screens']):
        out.append(f'{slot}: assets/screens/{slot}.webp is not in screens.json')
    for page in [f for f in os.listdir(PUBLIC) if f.endswith('.html')]:
        with open(os.path.join(PUBLIC, page), encoding='utf-8') as f:
            html = f.read()
        for tag in re.findall(r'<img[^>]*/assets/screens/[^>]*>', html):
            slot = re.search(r'/assets/screens/([a-z0-9-]+)\.webp', tag).group(1)
            alt = re.search(r'alt="([^"]*)"', tag)
            if slot not in data['screens']:
                out.append(f'{page}: uses {slot}, which is not in screens.json')
            elif alt and alt.group(1) not in ('', data['screens'][slot]['alt']):
                out.append(f'{page}: alt text for {slot} differs from screens.json')
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    a = sub.add_parser('add', help='add or replace a screen')
    a.add_argument('slot')
    a.add_argument('image')
    a.add_argument('--source', default='')
    a.add_argument('--alt', default='')
    sub.add_parser('list', help='list the slots')
    sub.add_parser('check', help='check the manifest, files and pages agree')
    args = ap.parse_args()
    if args.cmd == 'add':
        add(args.slot, args.image, args.source, args.alt)
    elif args.cmd == 'list':
        for slot, e in load()['screens'].items():
            print(f'{slot:22} {e["size"][0]}x{e["size"][1]:<6} {e["source"]}')
    else:
        found = problems()
        print('\n'.join(found) or 'screens: all slots line up')
        sys.exit(1 if found else 0)


if __name__ == '__main__':
    main()
