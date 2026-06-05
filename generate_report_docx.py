"""
Generates the full Gestura Field Project Report as a Word document
with all Mermaid diagrams rendered as actual PNG images embedded inline.
Uses mermaid.ink API to render diagrams.
"""
import base64, re, os, io, time
import requests
from docx import Document
from docx.shared import Pt, Cm, Inches, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT

# ── CONFIG ──
MD_PATH = os.path.join(
    os.path.expanduser("~"),
    ".gemini", "antigravity", "brain",
    "b3e789fc-dc36-4a4d-b6ac-bd42291e42aa",
    "Gestura_Field_Project_Report.md"
)
OUTPUT_PATH = r"c:\gestura1\Gestura-web-dual-hand-ai-tracker\Gestura_Report_Final.docx"
IMG_DIR = r"c:\gestura1\Gestura-web-dual-hand-ai-tracker\report_images"
os.makedirs(IMG_DIR, exist_ok=True)

# ── STEP 1: Extract all mermaid blocks from the markdown ──
print("Reading markdown file...")
with open(MD_PATH, 'r', encoding='utf-8') as f:
    md_text = f.read()
    f.seek(0)
    lines = f.readlines()

# Find all mermaid code blocks and their figure captions
mermaid_blocks = []
pattern = re.compile(r'```mermaid\n(.*?)```', re.DOTALL)
for match in pattern.finditer(md_text):
    code = match.group(1).strip()
    # Find the figure caption after this block
    end_pos = match.end()
    after = md_text[end_pos:end_pos+200]
    caption_match = re.search(r'\*(.+?)\*', after)
    caption = caption_match.group(1) if caption_match else f"Diagram {len(mermaid_blocks)+1}"
    mermaid_blocks.append({'code': code, 'caption': caption})

print(f"Found {len(mermaid_blocks)} Mermaid diagrams to render.")

# ── STEP 2: Render each diagram to PNG via mermaid.ink ──
rendered_images = {}
for idx, block in enumerate(mermaid_blocks):
    filename = f"diagram_{idx+1}.png"
    filepath = os.path.join(IMG_DIR, filename)
    
    # Check if already rendered (cache)
    if os.path.exists(filepath) and os.path.getsize(filepath) > 1000:
        print(f"  [{idx+1}/{len(mermaid_blocks)}] Cached: {block['caption'][:50]}")
        rendered_images[block['caption']] = filepath
        continue
    
    print(f"  [{idx+1}/{len(mermaid_blocks)}] Rendering: {block['caption'][:50]}...")
    
    try:
        # Encode for mermaid.ink
        encoded = base64.urlsafe_b64encode(block['code'].encode('utf-8')).decode('utf-8')
        url = f"https://mermaid.ink/img/{encoded}?bgColor=white&theme=default&width=800"
        
        resp = requests.get(url, timeout=30)
        if resp.status_code == 200 and len(resp.content) > 500:
            with open(filepath, 'wb') as img_f:
                img_f.write(resp.content)
            rendered_images[block['caption']] = filepath
            print(f"    OK Saved ({len(resp.content)} bytes)")
        else:
            print(f"    FAIL API returned status {resp.status_code}, size {len(resp.content)}")
    except Exception as e:
        print(f"    FAIL Error: {e}")
    
    time.sleep(0.5)  # Rate limiting

print(f"\nSuccessfully rendered {len(rendered_images)}/{len(mermaid_blocks)} diagrams.\n")

# ── STEP 3: Build Word Document ──
print("Building Word document...")
doc = Document()

# Page Setup
for section in doc.sections:
    section.top_margin = Cm(2.54)
    section.bottom_margin = Cm(2.54)
    section.left_margin = Cm(3.17)
    section.right_margin = Cm(2.54)

# Default font
style = doc.styles['Normal']
style.font.name = 'Times New Roman'
style.font.size = Pt(12)
style.font.color.rgb = RGBColor(0, 0, 0)

for level in range(1, 5):
    hs = doc.styles[f'Heading {level}']
    hs.font.name = 'Times New Roman'
    hs.font.color.rgb = RGBColor(0, 0, 0)
    hs.font.size = Pt([0, 16, 14, 13, 12][level])

# Helpers
def clean_inline(text):
    text = re.sub(r'\*\*(.*?)\*\*', r'\1', text)
    text = re.sub(r'\*(.*?)\*', r'\1', text)
    text = re.sub(r'`(.*?)`', r'\1', text)
    text = re.sub(r'\[(.*?)\]\(.*?\)', r'\1', text)
    text = text.replace('&nbsp;', '')
    return text.strip()

def add_table(header_line, rows):
    cols = [c.strip() for c in header_line.strip('|').split('|')]
    num_cols = len(cols)
    if num_cols == 0:
        return
    table = doc.add_table(rows=1, cols=num_cols)
    table.style = 'Table Grid'
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    hdr = table.rows[0]
    for i, col in enumerate(cols):
        cell = hdr.cells[i]
        cell.text = ''
        p = cell.paragraphs[0]
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        run = p.add_run(clean_inline(col))
        run.font.bold = True
        run.font.size = Pt(11)
        run.font.name = 'Times New Roman'
    for row_line in rows:
        cells_data = [c.strip() for c in row_line.strip('|').split('|')]
        row = table.add_row()
        for i, val in enumerate(cells_data):
            if i < num_cols:
                cell = row.cells[i]
                cell.text = ''
                p = cell.paragraphs[0]
                run = p.add_run(clean_inline(val))
                run.font.size = Pt(11)
                run.font.name = 'Times New Roman'
    doc.add_paragraph()

def add_code_block(code_lines):
    for line in code_lines:
        p = doc.add_paragraph()
        p.paragraph_format.space_before = Pt(0)
        p.paragraph_format.space_after = Pt(0)
        p.paragraph_format.line_spacing = Pt(14)
        p.paragraph_format.left_indent = Cm(1)
        run = p.add_run(line.rstrip())
        run.font.name = 'Consolas'
        run.font.size = Pt(9)
        run.font.color.rgb = RGBColor(0, 0, 128)

def insert_mermaid_image(caption_text):
    """Try to insert a pre-rendered mermaid diagram image."""
    for cap, path in rendered_images.items():
        if cap in caption_text or caption_text in cap:
            try:
                doc.add_picture(path, width=Inches(5.5))
                last_paragraph = doc.paragraphs[-1]
                last_paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
                return True
            except Exception as e:
                print(f"    Warning: Could not insert image for '{caption_text[:40]}': {e}")
                return False
    return False

# ── Parse the markdown ──
i = 0
in_code = False
code_buf = []
code_lang = ''
in_table = False
table_header = ''
table_rows = []
pending_mermaid_caption = None

while i < len(lines):
    line = lines[i]
    raw = line.rstrip('\n').rstrip('\r')

    # Code block start
    if raw.strip().startswith('```') and not in_code:
        lang = raw.strip()[3:].strip()
        in_code = True
        code_lang = lang
        code_buf = []
        i += 1
        continue

    # Code block end
    if raw.strip() == '```' and in_code:
        in_code = False
        if code_lang == 'mermaid':
            # The next non-empty line should be the caption
            pending_mermaid_caption = '\n'.join(code_buf)
        else:
            add_code_block(code_buf)
        code_buf = []
        code_lang = ''
        i += 1
        continue

    if in_code:
        code_buf.append(raw)
        i += 1
        continue

    # Figure captions - insert the mermaid image here
    if raw.strip().startswith('*Figure') and raw.strip().endswith('*'):
        caption_text = raw.strip().strip('*')
        
        if pending_mermaid_caption is not None:
            # Try to insert the rendered image
            inserted = insert_mermaid_image(caption_text)
            if not inserted:
                # Fallback: add placeholder
                p = doc.add_paragraph()
                p.alignment = WD_ALIGN_PARAGRAPH.CENTER
                run = p.add_run('[Diagram — see appendix for Mermaid source code]')
                run.font.italic = True
                run.font.size = Pt(10)
                run.font.color.rgb = RGBColor(100, 100, 100)
                run.font.name = 'Times New Roman'
            pending_mermaid_caption = None
        
        # Add caption below
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        run = p.add_run(caption_text)
        run.font.italic = True
        run.font.size = Pt(11)
        run.font.name = 'Times New Roman'
        i += 1
        continue

    # Table handling
    if '|' in raw and raw.strip().startswith('|') and raw.strip().endswith('|'):
        if not in_table:
            in_table = True
            table_header = raw
            table_rows = []
            i += 1
            continue
        elif re.match(r'^\s*\|[\s\-:|]+\|\s*$', raw):
            i += 1
            continue
        else:
            table_rows.append(raw)
            i += 1
            continue
    elif in_table:
        in_table = False
        add_table(table_header, table_rows)

    if raw.strip() == '---':
        doc.add_page_break()
        i += 1
        continue

    # Headings
    if raw.startswith('# ') and not raw.startswith('## '):
        h = doc.add_heading(raw[2:].strip(), level=1)
        h.alignment = WD_ALIGN_PARAGRAPH.CENTER
        i += 1
        continue
    if raw.startswith('## '):
        doc.add_heading(raw[3:].strip(), level=2)
        i += 1
        continue
    if raw.startswith('### '):
        doc.add_heading(raw[4:].strip(), level=3)
        i += 1
        continue
    if raw.startswith('#### '):
        doc.add_heading(raw[5:].strip(), level=4)
        i += 1
        continue

    # Blockquotes
    if raw.strip().startswith('> '):
        text = raw.strip()[2:]
        if text.startswith('[!'):
            i += 1
            continue
        p = doc.add_paragraph()
        p.paragraph_format.left_indent = Cm(1.5)
        run = p.add_run(clean_inline(text))
        run.font.italic = True
        run.font.name = 'Times New Roman'
        i += 1
        continue

    # Bullets
    if raw.strip().startswith('- ') or raw.strip().startswith('* '):
        text = raw.strip()
        if text.startswith('- '):
            text = text[2:]
        elif text.startswith('* '):
            text = text[2:]
        p = doc.add_paragraph(clean_inline(text), style='List Bullet')
        for run in p.runs:
            run.font.name = 'Times New Roman'
            run.font.size = Pt(12)
        i += 1
        continue

    # Numbered lists
    m = re.match(r'^\s*(\d+)\.\s+(.*)', raw)
    if m:
        p = doc.add_paragraph(clean_inline(m.group(2)), style='List Number')
        for run in p.runs:
            run.font.name = 'Times New Roman'
            run.font.size = Pt(12)
        i += 1
        continue

    if raw.strip() == '':
        i += 1
        continue

    # Normal paragraph
    text = clean_inline(raw)
    if text:
        p = doc.add_paragraph(text)
        for run in p.runs:
            run.font.name = 'Times New Roman'
            run.font.size = Pt(12)
    i += 1

if in_table:
    add_table(table_header, table_rows)

# Save
doc.save(OUTPUT_PATH)
print(f"\nDONE! Word document saved to: {OUTPUT_PATH}")
print(f"   Images embedded: {len(rendered_images)}")
