import os
import re
from docx import Document
from docx.shared import Pt, Cm, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT

doc = Document()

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

md_path = r"C:\Users\Ashley Rodrigues\.gemini\antigravity\brain\00bb4e35-2c4d-4f17-b399-0a6224383b9b\Gestura_App_Documentation.md"

with open(md_path, 'r', encoding='utf-8') as f:
    lines = f.readlines()

def add_heading(text, level):
    h = doc.add_heading(text.strip(), level=level)
    for run in h.runs:
        run.font.color.rgb = RGBColor(0x0F, 0x11, 0x1A)
    return h

def clean_inline(text):
    text = re.sub(r'\*\*(.*?)\*\*', r'\1', text)
    text = re.sub(r'\*(.*?)\*', r'\1', text)
    text = re.sub(r'`(.*?)`', r'\1', text)
    text = re.sub(r'\[(.*?)\]\(.*?\)', r'\1', text)
    return text.strip()

i = 0
while i < len(lines):
    line = lines[i]
    raw = line.rstrip('\n').rstrip('\r')

    if raw.strip() == '---':
        i += 1
        continue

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

    if raw.strip().startswith('- ') or raw.strip().startswith('* '):
        text = raw.strip()[2:]
        p = doc.add_paragraph(clean_inline(text), style='List Bullet')
        i += 1
        continue

    m = re.match(r'^\s*(\d+)\.\s+(.*)', raw)
    if m:
        p = doc.add_paragraph(clean_inline(m.group(2)), style='List Number')
        i += 1
        continue

    if raw.strip() == '':
        i += 1
        continue

    text = clean_inline(raw)
    if text:
        p = doc.add_paragraph(text)
    i += 1

output_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'Gestura_App_Documentation.docx')
doc.save(output_path)
print(f"Word document saved to: {output_path}")
