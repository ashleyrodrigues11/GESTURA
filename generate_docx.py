"""
Converts the Gestura_Documentation.md into a formatted Word document.
"""
from docx import Document
from docx.shared import Pt, Inches, Cm, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT
import re, os

doc = Document()

# -- Page margins
for section in doc.sections:
    section.top_margin = Cm(2.54)
    section.bottom_margin = Cm(2.54)
    section.left_margin = Cm(2.54)
    section.right_margin = Cm(2.54)

style = doc.styles['Normal']
font = style.font
font.name = 'Calibri'
font.size = Pt(11)
font.color.rgb = RGBColor(0x1A, 0x1A, 0x2E)

# -- Read the markdown
md_path = os.path.join(
    os.path.expanduser("~"),
    ".gemini", "antigravity", "brain",
    "b3e789fc-dc36-4a4d-b6ac-bd42291e42aa",
    "Gestura_Documentation.md"
)

with open(md_path, 'r', encoding='utf-8') as f:
    lines = f.readlines()

def add_heading(text, level):
    h = doc.add_heading(text.strip(), level=level)
    for run in h.runs:
        run.font.color.rgb = RGBColor(0x0F, 0x11, 0x1A)
    return h

def add_code_block(code_lines):
    for line in code_lines:
        p = doc.add_paragraph()
        p.style = doc.styles['Normal']
        p.paragraph_format.space_before = Pt(0)
        p.paragraph_format.space_after = Pt(0)
        p.paragraph_format.line_spacing = Pt(13)
        run = p.add_run(line.rstrip())
        run.font.name = 'Consolas'
        run.font.size = Pt(9)
        run.font.color.rgb = RGBColor(0x2B, 0x8A, 0x9E)

def add_table(header_line, rows):
    cols = [c.strip() for c in header_line.strip('|').split('|')]
    num_cols = len(cols)
    table = doc.add_table(rows=1, cols=num_cols)
    table.style = 'Light Grid Accent 1'
    table.alignment = WD_TABLE_ALIGNMENT.CENTER

    # Header
    hdr = table.rows[0]
    for i, col in enumerate(cols):
        cell = hdr.cells[i]
        cell.text = col.strip()
        for p in cell.paragraphs:
            p.alignment = WD_ALIGN_PARAGRAPH.CENTER
            for run in p.runs:
                run.font.bold = True
                run.font.size = Pt(9)

    # Data rows
    for row_line in rows:
        cells_data = [c.strip() for c in row_line.strip('|').split('|')]
        row = table.add_row()
        for i, val in enumerate(cells_data):
            if i < num_cols:
                cell = row.cells[i]
                # Clean markdown formatting
                clean = re.sub(r'\*\*(.*?)\*\*', r'\1', val)
                clean = re.sub(r'`(.*?)`', r'\1', clean)
                cell.text = clean.strip()
                for p in cell.paragraphs:
                    for run in p.runs:
                        run.font.size = Pt(9)

    doc.add_paragraph()  # spacing after table

def clean_inline(text):
    """Remove markdown inline formatting"""
    text = re.sub(r'\*\*(.*?)\*\*', r'\1', text)  # bold
    text = re.sub(r'\*(.*?)\*', r'\1', text)  # italic
    text = re.sub(r'`(.*?)`', r'\1', text)  # code
    text = re.sub(r'\[(.*?)\]\(.*?\)', r'\1', text)  # links
    return text.strip()

# -- Parse and convert
i = 0
in_code = False
code_buf = []
in_table = False
table_header = ''
table_rows = []
in_mermaid = False

while i < len(lines):
    line = lines[i]
    raw = line.rstrip('\n').rstrip('\r')

    # Skip mermaid blocks
    if '```mermaid' in raw:
        in_mermaid = True
        p = doc.add_paragraph('[Diagram — see markdown version for Mermaid rendering]')
        p.runs[0].font.italic = True
        p.runs[0].font.color.rgb = RGBColor(0x88, 0x88, 0x88)
        i += 1
        continue
    if in_mermaid:
        if raw.strip() == '```':
            in_mermaid = False
        i += 1
        continue

    # Code blocks
    if raw.strip().startswith('```') and not in_code:
        in_code = True
        code_buf = []
        i += 1
        continue
    if raw.strip() == '```' and in_code:
        in_code = False
        add_code_block(code_buf)
        doc.add_paragraph()
        i += 1
        continue
    if in_code:
        code_buf.append(raw)
        i += 1
        continue

    # Tables
    if '|' in raw and raw.strip().startswith('|') and raw.strip().endswith('|'):
        if not in_table:
            in_table = True
            table_header = raw
            table_rows = []
            i += 1
            continue
        elif re.match(r'^\s*\|[\s\-:|]+\|\s*$', raw):
            # separator line
            i += 1
            continue
        else:
            table_rows.append(raw)
            i += 1
            continue
    elif in_table:
        in_table = False
        add_table(table_header, table_rows)
        # Don't skip this line, process it below

    # Skip horizontal rules
    if raw.strip() == '---':
        i += 1
        continue

    # Headings
    if raw.startswith('# ') and not raw.startswith('## '):
        add_heading(raw[2:], 1)
        i += 1
        continue
    if raw.startswith('## '):
        add_heading(raw[3:], 2)
        i += 1
        continue
    if raw.startswith('### '):
        add_heading(raw[4:], 3)
        i += 1
        continue
    if raw.startswith('#### '):
        add_heading(raw[5:], 4)
        i += 1
        continue

    # Blockquotes / alerts
    if raw.strip().startswith('> '):
        text = raw.strip()[2:]
        if text.startswith('[!'):
            # Alert type
            i += 1
            continue
        p = doc.add_paragraph()
        p.paragraph_format.left_indent = Cm(1)
        run = p.add_run(clean_inline(text))
        run.font.italic = True
        run.font.color.rgb = RGBColor(0x2B, 0x8A, 0x9E)
        i += 1
        continue

    # Bullet points
    if raw.strip().startswith('- ') or raw.strip().startswith('* '):
        text = raw.strip()[2:]
        p = doc.add_paragraph(clean_inline(text), style='List Bullet')
        i += 1
        continue

    # Numbered lists
    m = re.match(r'^\s*(\d+)\.\s+(.*)', raw)
    if m:
        p = doc.add_paragraph(clean_inline(m.group(2)), style='List Number')
        i += 1
        continue

    # Empty lines
    if raw.strip() == '':
        i += 1
        continue

    # Normal paragraph
    text = clean_inline(raw)
    if text:
        p = doc.add_paragraph(text)
    i += 1

# Flush any remaining table
if in_table:
    add_table(table_header, table_rows)

# Save
output_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'Gestura_Documentation.docx')
doc.save(output_path)
print(f"Word document saved to: {output_path}")
