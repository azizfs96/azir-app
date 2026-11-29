#!/usr/bin/env python3
"""
Turn the owner's product spreadsheet into the CSV that `php artisan
catalog:import` reads.

    python3 scripts/catalog_xlsx_to_csv.py products.xlsx out.csv
    php artisan catalog:import out.csv

The sheet has Arabic/English name, brand, category and a "رابط المنتج" column
holding =HYPERLINK("https://products.easyapp.sa/<uuid>") formulas; the URL is
the product photo itself. The uuid becomes the stable external id so a
re-export updates products in place. The pack size ("33 جم", "1.5 L") is
pulled out of the name into `unit` when it is recognisable.

Needs: pip install openpyxl
"""
import csv
import re
import sys

import openpyxl

HEADERS = {
    'اسم المنتج بالعربي': 'name_ar',
    'اسم المنتج بالإنجليزي': 'name_en',
    'العلامة التجارية': 'brand',
    'العلامة التجارية (إنجليزي)': 'brand_en',
    'التصنيف': 'category',
    'التصنيف (إنجليزي)': 'category_en',
    'رابط المنتج': 'image_url',
}

URL_RE = re.compile(r'https?://[^\s"\')]+')
UUID_RE = re.compile(r'/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b', re.I)
# "33 gm", "1.5 L", "12 pcs", "6 x 250 ml" — taken from the English name first.
UNIT_EN = re.compile(
    r'(\d+(?:\.\d+)?\s*(?:x|×)\s*)?(\d+(?:\.\d+)?)\s*(kg|gm|gr|g|mg|ltr|lt|l|ml|cl|oz|lb|pcs|pc|pieces|piece|tablets|tabs|caps|capsules|sheets|bags|sachets|rolls)\b',
    re.I,
)
UNIT_AR = re.compile(
    r'(\d+(?:[.,]\d+)?\s*(?:x|×|\*)\s*)?(\d+(?:[.,]\d+)?)\s*(كجم|كغم|كغ|جرام|جم|غم|غ|ملجم|مجم|لتر|مل|حبات|حبة|قطع|قطعة|أكياس|كيس|أقراص|قرص|كبسولة|كبسولات|مناديل|لفات|لفة)(?!\S)',
)


def unit_of(name_en: str, name_ar: str) -> str:
    for rx, text in ((UNIT_EN, name_en), (UNIT_AR, name_ar)):
        if not text:
            continue
        matches = list(rx.finditer(text))
        if matches:
            m = matches[-1]  # the size is normally the last thing in the name
            return re.sub(r'\s+', ' ', m.group(0)).strip()[:40]
    return ''


def main(src: str, dst: str) -> None:
    wb = openpyxl.load_workbook(src, read_only=True)
    ws = wb.worksheets[0]
    rows = ws.iter_rows(values_only=True)
    header = [str(h).strip() if h else '' for h in next(rows)]
    idx = {HEADERS[h]: i for i, h in enumerate(header) if h in HEADERS}
    missing = [k for k in ('name_ar', 'image_url') if k not in idx]
    if missing:
        sys.exit(f'missing columns {missing}; sheet has {header}')

    out_fields = ['external_id', 'name_ar', 'name_en', 'brand', 'brand_en', 'category', 'category_en', 'unit', 'image_url']
    n_ok = n_skip = n_nolink = 0
    with open(dst, 'w', newline='', encoding='utf-8') as fh:
        w = csv.DictWriter(fh, fieldnames=out_fields)
        w.writeheader()
        for row in rows:
            get = lambda k: (str(row[idx[k]]).strip() if k in idx and row[idx[k]] is not None else '')
            name_ar = get('name_ar')
            if not name_ar:
                n_skip += 1
                continue
            url_m = URL_RE.search(get('image_url'))
            url = url_m.group(0) if url_m else ''
            uuid_m = UUID_RE.search(url) if url else None
            if not url:
                n_nolink += 1
            w.writerow({
                'external_id': uuid_m.group(1).lower() if uuid_m else '',
                'name_ar': name_ar,
                'name_en': get('name_en'),
                'brand': get('brand'),
                'brand_en': get('brand_en'),
                'category': get('category'),
                'category_en': get('category_en'),
                'unit': unit_of(get('name_en'), name_ar),
                'image_url': url,
            })
            n_ok += 1
    print(f'wrote {n_ok} rows to {dst} ({n_skip} without a name skipped, {n_nolink} without a photo)')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
