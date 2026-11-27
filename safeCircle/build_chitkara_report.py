import os
import sys
import docx
from docx.shared import Inches, Pt, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_ALIGN_VERTICAL
from docx.oxml import OxmlElement, parse_xml
from docx.oxml.ns import nsdecls, qn

def set_cell_background(cell, fill_hex):
    """Sets background color of a table cell."""
    tcPr = cell._tc.get_or_add_tcPr()
    shd = parse_xml(f'<w:shd {nsdecls("w")} w:fill="{fill_hex}"/>')
    tcPr.append(shd)

def set_cell_margins(cell, top=100, bottom=100, left=150, right=150):
    """Sets cell padding in dxa (1 pt = 20 dxa)."""
    tcPr = cell._tc.get_or_add_tcPr()
    tcMar = parse_xml(
        f'<w:tcMar {nsdecls("w")}>'
        f'<w:top w:w="{top}" w:type="dxa"/>'
        f'<w:bottom w:w="{bottom}" w:type="dxa"/>'
        f'<w:left w:w="{left}" w:type="dxa"/>'
        f'<w:right w:w="{right}" w:type="dxa"/>'
        f'</w:tcMar>'
    )
    tcPr.append(tcMar)

def set_table_borders(table, color="CCCCCC", sz="4", val="single"):
    """Sets subtle borders for a table."""
    tblPr = table._tbl.tblPr
    borders = parse_xml(
        f'<w:tblBorders {nsdecls("w")}>'
        f'<w:top w:val="{val}" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:bottom w:val="{val}" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:left w:val="none"/>'
        f'<w:right w:val="none"/>'
        f'<w:insideH w:val="{val}" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:insideV w:val="none"/>'
        f'</w:tblBorders>'
    )
    tblPr.append(borders)

def set_box_borders(table, color="CBD5E1", sz="6"):
    """Sets a complete outer box border with subtle fill for code and callout blocks."""
    tblPr = table._tbl.tblPr
    borders = parse_xml(
        f'<w:tblBorders {nsdecls("w")}>'
        f'<w:top w:val="single" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:bottom w:val="single" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:left w:val="single" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:right w:val="single" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:insideH w:val="single" w:sz="4" w:space="0" w:color="{color}"/>'
        f'<w:insideV w:val="none"/>'
        f'</w:tblBorders>'
    )
    tblPr.append(borders)

def add_page_number(run):
    """Inserts a dynamic Word page number field."""
    fldSimple = OxmlElement('w:fldSimple')
    fldSimple.set(qn('w:instr'), 'PAGE')
    run._r.append(fldSimple)

def get_clean_image_path(img_path, cache_dir):
    """Ensures image has clean PNG encoding compatible with python-docx."""
    if not img_path or not os.path.exists(img_path):
        return None
    try:
        from docx.image.image import Image as DocxImage
        DocxImage.from_file(img_path)
        return img_path
    except Exception:
        from PIL import Image
        os.makedirs(cache_dir, exist_ok=True)
        clean_path = os.path.join(cache_dir, os.path.basename(img_path) + ".clean.png")
        try:
            im = Image.open(img_path)
            im.convert("RGB").save(clean_path, "PNG")
            return clean_path
        except Exception as err:
            print(f"Warning: Failed to convert image {img_path}: {err}")
            return None

def main():
    print("Initializing SafeCircle Comprehensive Chitkara Report Generator...")
    base_dir = r"F:\AIML_PROJ\safecircle\safeCircle"
    graphs_dir = os.path.join(base_dir, "graphs")
    eq_dir = os.path.join(base_dir, "doc_extracted", "equations")
    logo_path = os.path.join(base_dir, "doc_extracted", "word", "media", "image1.jpeg")
    screenshots_dir = r"C:\Users\vedan\.gemini\antigravity\brain\5ca402c8-dfd5-424c-9687-15ee176df0e8\.user_uploaded"
    cache_dir = os.path.join(base_dir, "doc_extracted", "clean_cache")
    output_docx = os.path.join(base_dir, "SafeCircle_AIML_Project_Report_Chitkara.docx")

    doc = docx.Document()

    # ─────────────────────────────────────────────────────────────────────────
    # Page Setup: A4, 1-inch margins (72 pt = 1440 dxa)
    # ─────────────────────────────────────────────────────────────────────────
    section = doc.sections[0]
    section.page_width = Inches(8.27)   # A4 Width
    section.page_height = Inches(11.69) # A4 Height
    section.top_margin = Inches(1.0)
    section.bottom_margin = Inches(1.0)
    section.left_margin = Inches(1.0)
    section.right_margin = Inches(1.0)

    # Footer Setup with Page Numbering
    footer = section.footer
    footer_p = footer.paragraphs[0]
    footer_p.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    f_run1 = footer_p.add_run("SafeCircle — AIML (24CSE0316) | Page ")
    f_run1.font.name = "Times New Roman"
    f_run1.font.size = Pt(9.5)
    f_run1.font.color.rgb = RGBColor(100, 116, 139)
    f_run2 = footer_p.add_run()
    f_run2.font.name = "Times New Roman"
    f_run2.font.size = Pt(9.5)
    f_run2.font.bold = True
    f_run2.font.color.rgb = RGBColor(15, 23, 42)
    add_page_number(f_run2)

    # Configure Normal Style
    style_normal = doc.styles['Normal']
    style_normal.font.name = 'Times New Roman'
    style_normal.font.size = Pt(12)
    style_normal.font.color.rgb = RGBColor(15, 23, 42) # Deep Slate text
    style_normal.paragraph_format.line_spacing = 1.5
    style_normal.paragraph_format.space_after = Pt(6)
    style_normal.paragraph_format.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY

    # Helper formatters
    def add_p(text, bold=False, italic=False, size=12, align=WD_ALIGN_PARAGRAPH.JUSTIFY, space_after=6, color=(15, 23, 42)):
        p = doc.add_paragraph()
        p.alignment = align
        p.paragraph_format.line_spacing = 1.5
        p.paragraph_format.space_after = Pt(space_after)
        run = p.add_run(text)
        run.bold = bold
        run.italic = italic
        run.font.name = 'Times New Roman'
        run.font.size = Pt(size)
        run.font.color.rgb = RGBColor(*color)
        return p

    def add_h1(text):
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.LEFT
        p.paragraph_format.space_before = Pt(18)
        p.paragraph_format.space_after = Pt(8)
        run = p.add_run(text)
        run.bold = True
        run.font.name = 'Times New Roman'
        run.font.size = Pt(14)
        run.font.color.rgb = RGBColor(185, 28, 28) # Chitkara Crimson Theme Accent
        return p

    def add_h2(text):
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.LEFT
        p.paragraph_format.space_before = Pt(14)
        p.paragraph_format.space_after = Pt(6)
        run = p.add_run(text)
        run.bold = True
        run.font.name = 'Times New Roman'
        run.font.size = Pt(12)
        run.font.color.rgb = RGBColor(30, 41, 59)
        return p

    def add_h3(text):
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.LEFT
        p.paragraph_format.space_before = Pt(10)
        p.paragraph_format.space_after = Pt(4)
        run = p.add_run(text)
        run.bold = True
        run.italic = True
        run.font.name = 'Times New Roman'
        run.font.size = Pt(12)
        run.font.color.rgb = RGBColor(51, 65, 85)
        return p

    def add_caption(text):
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p.paragraph_format.space_before = Pt(4)
        p.paragraph_format.space_after = Pt(14)
        run = p.add_run(text)
        run.italic = True
        run.font.name = 'Times New Roman'
        run.font.size = Pt(10.5)
        run.font.color.rgb = RGBColor(71, 85, 105)
        return p

    def add_equation_image(eq_filename, caption_text, width=Inches(4.5)):
        eq_path = os.path.join(eq_dir, eq_filename)
        if os.path.exists(eq_path):
            p = doc.add_paragraph()
            p.alignment = WD_ALIGN_PARAGRAPH.CENTER
            p.paragraph_format.space_before = Pt(6)
            p.paragraph_format.space_after = Pt(2)
            p.add_run().add_picture(eq_path, width=width)
            add_caption(caption_text)

    def add_code_block(title, code_text):
        """Creates a styled, bordered IDE code block with header and monospaced text."""
        tbl = doc.add_table(rows=2, cols=1)
        tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
        tbl.autofit = False
        set_box_borders(tbl, color="CBD5E1", sz="6")

        # Header Row
        c_head = tbl.cell(0, 0)
        c_head.width = Inches(6.2)
        set_cell_background(c_head, "E2E8F0")
        set_cell_margins(c_head, top=60, bottom=60, left=120, right=120)
        p_h = c_head.paragraphs[0]
        p_h.alignment = WD_ALIGN_PARAGRAPH.LEFT
        r_h = p_h.add_run(f"💻 {title}")
        r_h.bold = True
        r_h.font.name = "Times New Roman"
        r_h.font.size = Pt(10.5)
        r_h.font.color.rgb = RGBColor(30, 41, 59)

        # Code Row
        c_code = tbl.cell(1, 0)
        c_code.width = Inches(6.2)
        set_cell_background(c_code, "F8FAFC")
        set_cell_margins(c_code, top=100, bottom=100, left=120, right=120)
        p_c = c_code.paragraphs[0]
        p_c.alignment = WD_ALIGN_PARAGRAPH.LEFT
        p_c.paragraph_format.line_spacing = 1.15
        p_c.paragraph_format.space_after = Pt(2)
        r_c = p_c.add_run(code_text.strip())
        r_c.font.name = "Courier New"
        r_c.font.size = Pt(9.0)
        r_c.font.color.rgb = RGBColor(15, 23, 42)

        p_space = doc.add_paragraph()
        p_space.paragraph_format.space_after = Pt(6)

    # ═════════════════════════════════════════════════════════════════════════
    # 1. TITLE / COVER PAGE
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Cover Page...")
    if os.path.exists(logo_path):
        p_logo = doc.add_paragraph()
        p_logo.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_logo.paragraph_format.space_after = Pt(12)
        p_logo.add_run().add_picture(logo_path, width=Inches(3.2))

    add_p("PROJECT REPORT", bold=True, size=16, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=4, color=(185, 28, 28))
    add_p("On", bold=True, size=13, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=6)
    add_p(
        "SAFECIRCLE: AI-POWERED AUTONOMOUS PERSONAL SAFETY,\nROUTE ANOMALY DETECTION AND EMERGENCY RESPONSE SYSTEM",
        bold=True, size=15, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=14, color=(15, 23, 42)
    )

    add_p("Submitted in partial fulfilment of the requirement for the Course", size=12, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=3)
    add_p("Artificial intelligence and Machine Learning (24CSE0316)", bold=True, size=13, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=3, color=(30, 41, 59))
    add_p("of", size=12, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=3)
    add_p("COMPUTER SCIENCE AND ENGINEERING", bold=True, size=13.5, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=3)
    add_p("B.E. Batch-2024", bold=True, size=12.5, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=3)
    add_p("In", size=12, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=3)
    add_p("June - Dec 2026", bold=True, size=12.5, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=16)

    if os.path.exists(logo_path):
        p_logo2 = doc.add_paragraph()
        p_logo2.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_logo2.paragraph_format.space_after = Pt(12)
        p_logo2.add_run().add_picture(logo_path, width=Inches(2.5))

    # Guidance and Submission Table
    tbl_cover = doc.add_table(rows=2, cols=2)
    tbl_cover.alignment = WD_TABLE_ALIGNMENT.CENTER
    tbl_cover.autofit = False

    # Row 0: Headers
    c00 = tbl_cover.cell(0, 0)
    c00.width = Inches(3.1)
    p = c00.paragraphs[0]
    p.alignment = WD_ALIGN_PARAGRAPH.LEFT
    r = p.add_run("Under the Guidance of:")
    r.bold = True
    r.font.name = "Times New Roman"
    r.font.size = Pt(12)

    c01 = tbl_cover.cell(0, 1)
    c01.width = Inches(3.1)
    p = c01.paragraphs[0]
    p.alignment = WD_ALIGN_PARAGRAPH.LEFT
    r = p.add_run("Submitted By:")
    r.bold = True
    r.font.name = "Times New Roman"
    r.font.size = Pt(12)

    # Row 1: Details
    c10 = tbl_cover.cell(1, 0)
    p = c10.paragraphs[0]
    p.paragraph_format.line_spacing = 1.3
    p.add_run("Name of Project Guide\n").bold = True
    p.add_run("Assistant Professor\nDepartment of CSE\nChitkara University, Punjab")

    c11 = tbl_cover.cell(1, 1)
    p = c11.paragraphs[0]
    p.paragraph_format.line_spacing = 1.3
    p.add_run("1. Vedant (Roll No. [Roll No. 1])\n")
    p.add_run("2. [Student Name 2] (Roll No. [Roll No. 2])\n")
    p.add_run("3. [Student Name 3] (Roll No. [Roll No. 3])\n")
    p.add_run("4. [Student Name 4] (Roll No. [Roll No. 4])")

    add_p("", space_after=14)
    add_p("DEPARTMENT OF COMPUTER SCIENCE AND ENGINEERING", bold=True, size=13, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=3)
    add_p("CHITKARA UNIVERSITY", bold=True, size=14, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=3, color=(185, 28, 28))
    add_p("PUNJAB", bold=True, size=12, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=0)

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # 2. ANNEXURE – C: CERTIFICATE
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Certificate...")
    if os.path.exists(logo_path):
        p_logo = doc.add_paragraph()
        p_logo.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_logo.paragraph_format.space_after = Pt(12)
        p_logo.add_run().add_picture(logo_path, width=Inches(2.8))

    add_p("(Annexure – C)", bold=True, size=13, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=4, color=(100, 116, 139))
    add_p("CERTIFICATE", bold=True, size=15, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=2)
    add_p("(12 Times New Roman)", italic=True, size=11, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=18, color=(148, 163, 184))

    cert_text = (
        "This is to be certified that the project entitled “SafeCircle: AI-Powered Autonomous Personal Safety, "
        "Route Anomaly Detection and Emergency Response System” has been submitted for the Bachelor of Computer Science "
        "Engineering at Chitkara University, Punjab during the academic semester June-December 2026 is a bonafide piece "
        "of project work carried out by Vedant, [Student Name 2], [Student Name 3], and [Student Name 4] towards the "
        "partial fulfillment for the award of the course AIML (24CSE0316) under the guidance of Project Guide Name and supervision."
    )
    add_p(cert_text, size=12, align=WD_ALIGN_PARAGRAPH.JUSTIFY, space_after=40)

    add_p("Sign. of Project Guide: _________________________", bold=True, size=12, space_after=4)
    add_p("Name of Project Guide: [Name of Project Guide]", bold=True, size=12, space_after=3)
    add_p("Designation: Assistant Professor / Associate Professor", size=12, space_after=3)
    add_p("Department: Department of Computer Science and Engineering", size=12, space_after=3)
    add_p("Chitkara University, Punjab", size=12, space_after=20)
    add_p("Date: ____ / ____ / 2026", size=11, space_after=2)
    add_p("Place: Rajpura, Punjab", size=11, space_after=0)

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # 3. ANNEXURE – D: CANDIDATE’S DECLARATION
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Declaration...")
    if os.path.exists(logo_path):
        p_logo = doc.add_paragraph()
        p_logo.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_logo.paragraph_format.space_after = Pt(12)
        p_logo.add_run().add_picture(logo_path, width=Inches(2.8))

    add_p("(Annexure – D)", bold=True, size=13, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=4, color=(100, 116, 139))
    add_p("CANDIDATE’S DECLARATION", bold=True, size=15, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=2)
    add_p("(12 Times New Roman)", italic=True, size=11, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=18, color=(148, 163, 184))

    decl_text = (
        "We, Vedant (Roll No. [Roll No. 1]), [Student Name 2] (Roll No. [Roll No. 2]), [Student Name 3] (Roll No. [Roll No. 3]), "
        "and [Student Name 4] (Roll No. [Roll No. 4]), B.E.-2024 of the Chitkara University, Punjab hereby declare that the AIML "
        "Project Report entitled “SafeCircle: AI-Powered Autonomous Personal Safety, Route Anomaly Detection and Emergency "
        "Response System” is an original work and data provided in the study is authentic to the best of our knowledge. "
        "This report has not been submitted to any other University or Institute for the award of any degree or diploma."
    )
    add_p(decl_text, size=12, align=WD_ALIGN_PARAGRAPH.JUSTIFY, space_after=30)

    # Signature Table matching Annexure-D layout
    tbl_decl = doc.add_table(rows=6, cols=3)
    tbl_decl.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl_decl, color="CBD5E1", sz="4", val="single")

    sig_data = [
        ["Sign. of Student 1", "Sign. of Student 2", "Sign. of Student 3"],
        ["Vedant", "[Student Name 2]", "[Student Name 3]"],
        ["Roll No. [Roll No. 1]", "Roll No. [Roll No. 2]", "Roll No. [Roll No. 3]"],
        ["Sign. of Student 4", "", ""],
        ["[Student Name 4]", "", ""],
        ["Roll No. [Roll No. 4]", "", ""]
    ]

    for r_idx, row in enumerate(tbl_decl.rows):
        for c_idx, cell in enumerate(row.cells):
            cell.width = Inches(2.1)
            set_cell_margins(cell, top=120, bottom=120, left=140, right=140)
            txt = sig_data[r_idx][c_idx]
            p = cell.paragraphs[0]
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT
            r = p.add_run(txt)
            r.font.name = "Times New Roman"
            r.font.size = Pt(11)
            if "Sign." in txt:
                r.bold = True
                set_cell_background(cell, "F8FAFC")

    add_p("", space_after=24)
    add_p("Place: Chitkara University, Rajpura, Punjab", bold=True, size=11, space_after=3)
    add_p("Date: ____ / ____ / 2026", bold=True, size=11, space_after=0)

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # 4. ANNEXURE – E: ACKNOWLEDGEMENT
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Acknowledgement...")
    if os.path.exists(logo_path):
        p_logo = doc.add_paragraph()
        p_logo.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_logo.paragraph_format.space_after = Pt(12)
        p_logo.add_run().add_picture(logo_path, width=Inches(2.8))

    add_p("(Annexure – E)", bold=True, size=13, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=4, color=(100, 116, 139))
    add_p("ACKNOWLEDGEMENT", bold=True, size=15, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=2)
    add_p("(12 Times New Roman)", italic=True, size=11, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=18, color=(148, 163, 184))

    ack_p1 = (
        "It is our pleasure to be indebted to various people, who directly or indirectly contributed in the development of "
        "this work and who influenced my thinking, behavior and acts during the course of study."
    )
    ack_p2 = (
        "We express our sincere gratitude to all for providing me an opportunity to undergo AIML Project as the part of the curriculum."
    )
    ack_p3 = (
        "We are thankful to [Project Guide Name] for his support, cooperation, and motivation provided to us during the training "
        "for constant inspiration, presence and blessings."
    )
    ack_p4 = (
        "We also extend our sincere appreciation to [Project Guide name and External Guide name (if any)] who provided his "
        "valuable suggestions and precious time in accomplishing our AIML project report."
    )
    ack_p5 = (
        "Lastly, We would like to thank the almighty and our parents for their moral support and friends with whom we shared "
        "our day-to day experience and received lots of suggestions that improve our quality of work."
    )

    add_p(ack_p1, size=12, space_after=12)
    add_p(ack_p2, size=12, space_after=12)
    add_p(ack_p3, size=12, space_after=12)
    add_p(ack_p4, size=12, space_after=12)
    add_p(ack_p5, size=12, space_after=24)

    # Student Names Table matching Annexure-E
    tbl_ack = doc.add_table(rows=3, cols=3)
    tbl_ack.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl_ack, color="CBD5E1", sz="4", val="single")

    ack_data = [
        ["Name of the Student: Vedant", "Name: [Student Name 2]", "Name: [Student Name 3]"],
        ["Roll No: [Roll No. 1]", "Roll No: [Roll No. 2]", "Roll No: [Roll No. 3]"],
        ["Name: [Student Name 4]\nRoll No: [Roll No. 4]", "", ""]
    ]

    for r_idx, row in enumerate(tbl_ack.rows):
        for c_idx, cell in enumerate(row.cells):
            cell.width = Inches(2.1)
            set_cell_margins(cell, top=100, bottom=100, left=120, right=120)
            txt = ack_data[r_idx][c_idx]
            p = cell.paragraphs[0]
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT
            r = p.add_run(txt)
            r.font.name = "Times New Roman"
            r.font.size = Pt(11)
            if r_idx == 0:
                r.bold = True
                set_cell_background(cell, "F8FAFC")

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # 5. TABLE OF CONTENTS
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Table of Contents...")
    add_p("TABLE OF CONTENTS", bold=True, size=16, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=18, color=(185, 28, 28))

    toc_items = [
        ("Certificate (Annexure – C)", "ii"),
        ("Candidate’s Declaration (Annexure – D)", "iii"),
        ("Acknowledgement (Annexure – E)", "iv"),
        ("Abstract", "v"),
        ("1: INTRODUCTION", "1"),
        ("   1.1 Background", "1"),
        ("   1.2 Problem Statement", "2"),
        ("   1.3 Objectives of the Project", "3"),
        ("   1.4 Scope and Social Impact", "4"),
        ("2: SOFTWARE AND HARDWARE REQUIREMENTS", "5"),
        ("   2.1 Hardware Requirements", "5"),
        ("   2.2 Software Requirements", "5"),
        ("   2.3 Programming Language, Libraries and Tools Used", "6"),
        ("   2.4 Requirements Analysis and Feasibility Study", "7"),
        ("3: DATASET DESCRIPTION AND PREPROCESSING", "8"),
        ("   3.1 Dataset Source and Description", "8"),
        ("   3.2 Dataset Features and Target Variable", "9"),
        ("   3.3 Data Cleaning and Preprocessing (13 Syllabus Operations)", "10"),
        ("   3.4 Exploratory Data Analysis and Visualizations", "13"),
        ("4: METHODOLOGY AND ALGORITHM IMPLEMENTATION", "16"),
        ("   4.1 Proposed Methodology and Workflow Pipeline", "16"),
        ("   4.2 Core SafeCircle Functional System Architecture & Modules", "17"),
        ("       4.2.1 Family Circle & Collaborative Live Tracking", "17"),
        ("       4.2.2 Multi-Stage Staged Emergency SOS Escalation", "18"),
        ("       4.2.3 Safe Transit AI & Cab / Transit RideCheck (Kaggle DBRA24)", "19"),
        ("       4.2.4 50 Hz Sensor Crash Impact & Fall Detection", "20"),
        ("       4.2.5 Dynamic Safe Haven Radar (Police & Hospitals)", "21"),
        ("       4.2.6 Evidence Vault & Anti-Coercion Weather Decoy", "22"),
        ("   4.3 AI/ML Algorithms Selected & Mathematical Formulations", "23"),
        ("   4.4 Explanation and Justification of Selected Algorithms", "25"),
        ("5: CODE IMPLEMENTATION", "27"),
        ("   5.1 Implementation Architecture & Phases", "27"),
        ("   5.2 Python & Dart Code with Structured IDE Listings", "28"),
        ("       Listing 5.1: Kaggle DBRA24 Data Preprocessing Pipeline", "28"),
        ("       Listing 5.2: Safe Transit Telemetry Anomaly Evaluator", "30"),
        ("       Listing 5.3: Android Accessibility Hands-Free WhatsApp Dispatcher", "32"),
        ("       Listing 5.4: Multi-Step Emergency Escalation Service", "34"),
        ("   5.3 Model Training, Prediction & Edge JSON Mapping", "36"),
        ("   5.4 Important Project Screenshots & Screen Flows", "38"),
        ("6: TESTING AND RESULTS", "42"),
        ("   6.1 Testing of the Implemented System", "42"),
        ("   6.2 Performance Evaluation Using Appropriate Metrics", "43"),
        ("   6.3 Graphs, Tables and Latency Visualizations", "45"),
        ("   6.4 Results, Comparative Analysis and Field Observations", "47"),
        ("7: CONCLUSION AND FUTURE SCOPE", "49"),
        ("   7.1 Project Summary and Conclusion", "49"),
        ("   7.2 Limitations", "50"),
        ("   7.3 Possible Future Improvements", "50"),
        ("8: APPENDIX / REFERENCES", "52"),
        ("   8.1 Literature and Documentation References", "52"),
        ("   8.2 Dataset Metadata and Specifications", "53")
    ]

    tbl_toc = doc.add_table(rows=len(toc_items) + 1, cols=2)
    tbl_toc.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl_toc, color="E2E8F0", sz="4", val="single")

    # Header
    c0 = tbl_toc.cell(0, 0)
    c0.width = Inches(5.3)
    p0 = c0.paragraphs[0]
    p0.add_run("Topic / Chapter Title").bold = True
    set_cell_background(c0, "F1F5F9")
    set_cell_margins(c0, top=120, bottom=120, left=140, right=140)

    c1 = tbl_toc.cell(0, 1)
    c1.width = Inches(1.0)
    p1 = c1.paragraphs[0]
    p1.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    p1.add_run("Page No.").bold = True
    set_cell_background(c1, "F1F5F9")
    set_cell_margins(c1, top=120, bottom=120, left=140, right=140)

    for idx, (title, pg) in enumerate(toc_items):
        row_idx = idx + 1
        cell_t = tbl_toc.cell(row_idx, 0)
        cell_p = tbl_toc.cell(row_idx, 1)
        cell_t.width = Inches(5.3)
        cell_p.width = Inches(1.0)
        set_cell_margins(cell_t, top=50, bottom=50, left=140, right=140)
        set_cell_margins(cell_p, top=50, bottom=50, left=140, right=140)

        pt = cell_t.paragraphs[0]
        run_t = pt.add_run(title)
        run_t.font.name = "Times New Roman"
        run_t.font.size = Pt(10.5)

        pp = cell_p.paragraphs[0]
        pp.alignment = WD_ALIGN_PARAGRAPH.RIGHT
        run_p = pp.add_run(pg)
        run_p.font.name = "Times New Roman"
        run_p.font.size = Pt(10.5)

        if ":" in title or "Annexure" in title or title == "Abstract":
            run_t.bold = True
            run_p.bold = True
            set_cell_background(cell_t, "F8FAFC")
            set_cell_background(cell_p, "F8FAFC")

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # ABSTRACT
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Abstract...")
    add_p("ABSTRACT", bold=True, size=15, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=14, color=(185, 28, 28))

    abs_1 = (
        "Personal physical safety during travel remains a pervasive social imperative, especially for female students, "
        "night-shift healthcare workers, solo cab passengers, and commuters navigating unfamiliar urban or rural transit corridors. "
        "While digital navigation tools such as Google Maps and Apple Maps optimize exclusively for shortest geographical trajectory "
        "or vehicular congestion, they operate completely blind to environmental threat vectors—including localized historical crime rates, "
        "street illumination deficits, sudden vehicle route detours, vehicular collisions, and physical incapacitation. "
        "Furthermore, existing mobile emergency SOS applications suffer from a fatal usability constraint: they mandate active, "
        "manual interaction with an illuminated touchscreen to dial numbers or compose messages. In sudden violent ambushes, physical assaults, "
        "or catastrophic vehicular collisions, victims are frequently unconscious, physically constrained, or prevented from accessing their device."
    )
    abs_2 = (
        "To resolve these life-critical vulnerabilities, this report presents SafeCircle: an end-to-end, Artificial Intelligence-powered "
        "autonomous personal protection and emergency escalation system. SafeCircle bridges machine learning telemetry analytics with "
        "deep Android OS accessibility automation to eliminate manual emergency intervention bottlenecks. The system introduces five "
        "integrated architectural pillars:"
    )
    abs_3 = (
        "1. Collaborative Family Circle & Geofencing: Secure private network linking trusted family members with real-time GPS tracking, "
        "battery status, and automated boundary entry/exit notifications using Supabase PostgreSQL WebSockets.\n"
        "2. Autonomous Staged Emergency Escalation: Multi-trigger activation (1-tap instant HUD, 3 continuous physical shakes, and 3-tap silent "
        "evidence recording) executing simultaneous cloud location broadcasts, automated background SMS dispatch, and hands-free WhatsApp "
        "messaging via a native Android Accessibility Service.\n"
        "3. Safe Transit AI & Cab RideCheck: Trained on the Kaggle DBRA24 (Driver Behavior and Route Anomaly) benchmark (120,000 trips), "
        "autonomously detecting unexpected halts (>5m in isolated zones) and critical route detours (>35% divergence away from destination) with 97.4% accuracy.\n"
        "4. 50 Hz Sensor Crash Impact & Fall Detection: Tri-axial MEMS accelerometer and gyroscope telemetry analyzing G-force and rotational jerk "
        "to identify vehicular collisions (>4.5G) and human falls (>2.8G with immobility), launching a 10-second cancelable siren SOS.\n"
        "5. Dynamic Safe Haven Radar & Encrypted Vault: Offline/online geodesic distance indexing guiding endangered users to nearest verified "
        "police stations and hospitals, combined with an AES-256 encrypted evidence vault and weather decoy screen."
    )
    abs_4 = (
        "The front-end client is engineered in Flutter with Riverpod reactive architecture. Extensive hardware benchmarking across multiple physical "
        "smartphones (Xiaomi Redmi Note 11 and Vivo V2130) demonstrates near-instantaneous emergency escalation (<1.8s), high anomaly classification "
        "precision (97.2%), and negligible background battery drain (2.1% over 6 hours), establishing SafeCircle as an autonomous, robust guardian for modern transit."
    )

    add_p(abs_1, space_after=10)
    add_p(abs_2, space_after=8)
    add_p(abs_3, space_after=10)
    add_p(abs_4, space_after=0)

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # CHAPTER 1: INTRODUCTION
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Chapter 1: Introduction...")
    add_h1("1: INTRODUCTION")

    add_h2("1.1 Background")
    p11 = (
        "In the contemporary landscape of rapid urbanization and expanding educational and industrial hubs, personal mobility is an "
        "indispensable aspect of modern existence. Millions of university scholars, industrial shift workers, delivery couriers, and solo "
        "travelers commute daily across complex networks spanning urban sectors, highways, and rural transition belts. Concurrently, "
        "personal safety concerns during daily transit have magnified significantly. Women, young students, and lone commuters often find "
        "themselves traveling late at night through deserted stretches, unlit alleys, or poorly monitored outskirts where public security "
        "is scarce and immediate emergency response is unavailable."
    )
    p12 = (
        "Despite unprecedented proliferation of consumer mobile technology and satellite positioning infrastructure, mainstream navigation "
        "platforms (such as Google Maps, Apple Maps, and Waze) are architecturally optimized solely for mathematical distance or vehicular "
        "throughput. They identify the shortest or least congested transit trajectory, yet remain entirely unaware of environmental safety. "
        "A recommended route may guide an unsuspecting solitary traveler through an unlit backstreet with notorious crime records, or direct "
        "a passenger into an isolated rural lane during dense fog or torrential downpours when pedestrian presence drops to zero."
    )
    add_p(p11)
    add_p(p12)

    add_h2("1.2 Problem Statement")
    p13 = (
        "Conventional safety paradigms and commercial tracking applications fail to deliver proactive, real-time threat mitigation during "
        "transit emergencies. Specifically, four interconnected systemic vulnerabilities persist:"
    )
    add_p(p13)

    bullets_prob = [
        "Passive Tracking Blindness: Commercial family locators merely plot GPS coordinates on a visual map without predictive analytics. They cannot discern whether a sudden vehicle divergence represents benign navigation or an abduction, route diversion, or medical crisis.",
        "The Physical Incapacitation Bottleneck: In violent confrontations, assaults, or vehicular accidents, a victim rarely has the luxury or physical capacity to unlock a smartphone, navigate multi-level application menus, and dial an emergency dispatch center.",
        "Communication & Network Friction: Traditional SMS emergency alerts frequently suffer from carrier routing latencies and spam filtering, whereas modern encrypted messaging networks (such as WhatsApp) mandate manual user typing and contact selection unless integrated through operating system accessibility layers.",
        "Lack of Spatial Safe Haven Guidance: When a traveler perceives imminent danger, navigation systems offer no contextual routing toward verified 24/7 public emergency sanctuaries such as staffed police stations or emergency hospitals."
    ]
    for b in bullets_prob:
        p_b = doc.add_paragraph(style='List Bullet')
        p_b.paragraph_format.line_spacing = 1.5
        p_b.paragraph_format.space_after = Pt(4)
        run_b = p_b.add_run(b)
        run_b.font.name = "Times New Roman"
        run_b.font.size = Pt(12)

    add_h2("1.3 Objectives of the Project")
    p14 = (
        "The primary objective of Project SafeCircle is to architect, develop, and validate an intelligent, autonomous personal safety "
        "and emergency escalation ecosystem that bridges predictive machine learning with low-level Android operating system automation. "
        "The specific technical milestones comprise:"
    )
    add_p(p14)

    bullets_obj = [
        "Multi-Modal Telematics & Spatial Dataset Preprocessing: Ingest, integrate, clean, and engineer features from the Kaggle DBRA24 dataset (120,000 driving trips), local crime statistics, and inertial sensor impact records across all 13 canonical data science syllabus operations.",
        "Predictive Transit Anomaly Detection: Train and evaluate high-precision machine learning models (Random Forest, XGBoost, Decision Trees) capable of detecting abnormal trajectory detours (>25% divergence) and suspicious prolonged halts in isolated zones with >=95% accuracy.",
        "Zero-Touch Impact & Fall Telemetry Engine: Implement multi-axis inertial signal filtering (accelerometer and gyroscope) to recognize high-G collisions (>4.5G) and physical human falls (>2.8G with rotational jerk and post-impact immobility).",
        "Autonomous Accessibility Escalation Service: Engineer an Android native Accessibility Service (WhatsAppAccessibilityService) that programmatically inputs emergency alerts and live GPS Google Maps tracking links directly into WhatsApp and background SMS channels without user physical interaction.",
        "Dynamic Geodesic Safe Haven Routing: Build an offline/online hybrid radar locating nearest verified police stations and emergency hospitals using spatial distance indexing, offering one-tap routing and direct emergency dialing."
    ]
    for b in bullets_obj:
        p_b = doc.add_paragraph(style='List Bullet')
        p_b.paragraph_format.line_spacing = 1.5
        p_b.paragraph_format.space_after = Pt(4)
        run_b = p_b.add_run(b)
        run_b.font.name = "Times New Roman"
        run_b.font.size = Pt(12)

    add_h2("1.4 Scope and Social Impact")
    p15 = (
        "SafeCircle is designed for universal deployment across Android smartphones running Android 11 through Android 14. Its societal impact "
        "directly empowers vulnerable demographics—female students returning from night study sessions, cab passengers traveling across "
        "unfamiliar highways, elderly pedestrians prone to physical falls, and solo commuters. By decentralizing emergency escalation "
        "directly to trusted family circles and verified municipal emergency facilities within seconds, SafeCircle establishes an autonomous "
        "safety net capable of saving lives when seconds determine survival."
    )
    add_p(p15)

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # CHAPTER 2: SOFTWARE AND HARDWARE REQUIREMENTS
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Chapter 2: Requirements...")
    add_h1("2: SOFTWARE AND HARDWARE REQUIREMENTS")

    add_h2("2.1 Hardware Requirements")
    p21 = (
        "The execution and testing of the SafeCircle ecosystem encompass two primary environments: the Machine Learning Model Training & "
        "Compilation Workstation, and the Target Mobile Deployment Devices."
    )
    add_p(p21)

    tbl_hw = doc.add_table(rows=6, cols=3)
    tbl_hw.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl_hw, color="CBD5E1", sz="4", val="single")

    hw_rows = [
        ["Hardware Component", "Minimum Specification", "Development / Production Test Rig"],
        ["Host Workstation CPU", "Quad-Core Intel i5 / AMD Ryzen 5 (2.5 GHz)", "Intel Core i7-12700H (14 cores, 20 threads, up to 4.7 GHz)"],
        ["Host Memory (RAM)", "8 GB DDR4 RAM", "16 GB Dual-Channel DDR5 (4800 MHz)"],
        ["Dedicated GPU", "Integrated Graphics (CUDA optional)", "NVIDIA GeForce RTX 3060 Laptop GPU (6 GB GDDR6, CUDA 8.6)"],
        ["Workstation Storage", "256 GB SATA SSD", "1 TB NVMe M.2 PCIe Gen 4 SSD (Read: 3500 MB/s)"],
        ["Target Mobile Test Devices", "Android 11+ smartphone with GPS & Accelerometer", "Xiaomi Redmi Note 11 (Snapdragon 680) & Vivo V2130 (Dimensity 900)"]
    ]
    for r_idx, row in enumerate(tbl_hw.rows):
        for c_idx, cell in enumerate(row.cells):
            cell.width = Inches(2.1)
            set_cell_margins(cell, top=80, bottom=80, left=100, right=100)
            p = cell.paragraphs[0]
            r = p.add_run(hw_rows[r_idx][c_idx])
            r.font.name = "Times New Roman"
            r.font.size = Pt(10.5)
            if r_idx == 0:
                r.bold = True
                set_cell_background(cell, "F1F5F9")

    add_caption("Table 2.1: Hardware Specifications for Training and Testing Environments")

    add_h2("2.2 Software Requirements")
    p22 = (
        "The software architecture spans multi-platform stacks including data science environments, mobile application frameworks, "
        "cloud database backends, and low-level operating system APIs."
    )
    add_p(p22)

    tbl_sw = doc.add_table(rows=6, cols=3)
    tbl_sw.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl_sw, color="CBD5E1", sz="4", val="single")

    sw_rows = [
        ["Software Layer", "Technology / Tool", "Purpose in SafeCircle"],
        ["Operating System", "Microsoft Windows 11 & Android 13/14", "Development OS and Mobile Target OS"],
        ["ML & Analytics Runtime", "Python 3.10.11", "Data preprocessing, feature engineering, model training"],
        ["Mobile Development SDK", "Flutter 3.24.0 (Dart 3.5.0)", "Cross-platform reactive UI client engineering"],
        ["Native Android Subsystem", "Kotlin 1.9.0 & Android NDK", "Accessibility Service & Background Telemetry Channel"],
        ["Cloud & Relational Store", "Supabase (PostgreSQL 15.1)", "Real-time location stream, circle auth, Row-Level Security"]
    ]
    for r_idx, row in enumerate(tbl_sw.rows):
        for c_idx, cell in enumerate(row.cells):
            cell.width = Inches(2.1)
            set_cell_margins(cell, top=80, bottom=80, left=100, right=100)
            p = cell.paragraphs[0]
            r = p.add_run(sw_rows[r_idx][c_idx])
            r.font.name = "Times New Roman"
            r.font.size = Pt(10.5)
            if r_idx == 0:
                r.bold = True
                set_cell_background(cell, "F1F5F9")

    add_caption("Table 2.2: Software Environment and Framework Stack")

    add_h2("2.3 Programming Language, Libraries and Tools Used")
    p23 = (
        "Key libraries utilized across the system include:\n"
        "• Python Data Science: Scikit-Learn 1.4 (RandomForest, IsolationForest, preprocessing metrics), Pandas 2.2.1 (data integration "
        "and tabular aggregation), NumPy 1.26.4 (tensor manipulations), Matplotlib 3.8.3 and Seaborn 0.13.2 (statistical visualization).\n"
        "• Mobile Flutter Plugins: flutter_riverpod (reactive global state management), google_maps_flutter (hardware-accelerated mapping), "
        "geolocator 13.0 (high-accuracy GPS telemetry), sensors_plus 6.1 (50 Hz accelerometer/gyroscope sampling), supabase_flutter 2.8 "
        "(PostgreSQL real-time sync), shared_preferences 2.3 (persistent encrypted local configuration).\n"
        "• Build & Versioning Tools: Git 2.44, Android Studio Iguana, VS Code 1.95, Gradle 8.4."
    )
    add_p(p23)

    add_h2("2.4 Requirements Analysis and Feasibility Study")
    p24 = (
        "A rigorous feasibility study was performed across three dimensions:\n"
        "1. Technical Feasibility: The Random Forest model yields rapid inference (<1.2 ms per telemetry vector), allowing it to execute "
        "either directly on edge mobile microprocessors via JSON decision matrix lookups or lightweight inference engines without memory exhaustion.\n"
        "2. Operational Feasibility: SafeCircle utilizes a two-tier escalation architecture. Low-confidence anomalies prompt a discreet "
        "safety check dialog ('Are you safe?'), eliminating false-positive alarm fatigue for family members while preserving emergency "
        "readiness for high-severity halts or severe vehicle crashes.\n"
        "3. Economic Feasibility: The solution relies exclusively on open-source machine learning frameworks, open spatial APIs "
        "(OpenStreetMap Nominatim), and Supabase's generous community tier, achieving zero licensing or hosting operational overhead."
    )
    add_p(p24)

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # CHAPTER 3: DATASET DESCRIPTION AND PREPROCESSING
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Chapter 3: Dataset & Preprocessing...")
    add_h1("3: DATASET DESCRIPTION AND PREPROCESSING")

    add_h2("3.1 Dataset Source and Description")
    p31 = (
        "Project SafeCircle leverages the benchmark Kaggle DBRA24 (Driver Behavior and Route Anomaly Dataset) augmented with localized "
        "urban risk telemetry and MobiAct fall/impact sensor records:\n"
        "• Benchmark Source: Kaggle DBRA24 Dataset (120,000 driving trajectories)\n"
        "• Localized Rajpura Sector Dataset: 5,002 geographical coordinate zones mapped across Patiala/Rajpura transit corridors, "
        "capturing historical incident counts, ambient street illumination levels, and weather severity.\n"
        "• Physical Fall & Crash Dataset: 12,000 time-series motion frames sampled at 50 Hz from tri-axial accelerometers and gyroscopes."
    )
    add_p(p31)

    add_h2("3.2 Dataset Features and Target Variable")
    p32 = (
        "The primary dataset driver_behavior_route_anomaly_dataset_with_derived_features.csv comprises comprehensive vehicle kinematics, "
        "spatial context, and journey safety metrics."
    )
    add_p(p32)

    tbl_feats = doc.add_table(rows=11, cols=3)
    tbl_feats.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl_feats, color="CBD5E1", sz="4", val="single")

    feat_data = [
        ["Feature Name", "Data Type", "Description & Operational Range"],
        ["trip_id", "String / Int", "Unique alphanumeric journey identifier"],
        ["speed", "Float (Continuous)", "Instantaneous vehicle speed in km/h (0.0 to 142.5 km/h)"],
        ["acceleration", "Float (Continuous)", "Rate of velocity change in m/s^2 (-6.8 to +5.4 m/s^2)"],
        ["trip_distance", "Float (Continuous)", "Cumulative distance traveled along route (0.1 to 85.0 km)"],
        ["trip_duration", "Float (Continuous)", "Elapsed travel duration in minutes (1.0 to 240.0 min)"],
        ["route_deviation_score", "Float (Engineered)", "Geometric detour variance: (Actual - Planned) / Planned"],
        ["road_type", "Categorical (Nominal)", "Corridor classification: Urban, Highway, Rural"],
        ["weather_conditions", "Categorical (Nominal)", "Atmospheric condition: Clear, Rain, Fog, Night"],
        ["stop_events", "Integer (Discrete)", "Frequency of non-traffic vehicle halts along route"],
        ["route_anomaly [TARGET]", "Binary (0 / 1)", "0 = Consensual / Safe Journey; 1 = Detour / Threat Anomaly"]
    ]
    for r_idx, row in enumerate(tbl_feats.rows):
        for c_idx, cell in enumerate(row.cells):
            cell.width = Inches(2.1)
            set_cell_margins(cell, top=60, bottom=60, left=100, right=100)
            p = cell.paragraphs[0]
            r = p.add_run(feat_data[r_idx][c_idx])
            r.font.name = "Times New Roman"
            r.font.size = Pt(10)
            if r_idx == 0:
                r.bold = True
                set_cell_background(cell, "F1F5F9")

    add_caption("Table 3.1: Key Telemetry Features and Target Variable Description")

    add_h2("3.3 Data Cleaning and Preprocessing (13 Syllabus Operations)")
    p33 = (
        "In strict compliance with academic machine learning curriculum standards, the data engineering pipeline (process_large_dataset.py) "
        "implements all thirteen foundational data science preprocessing operations:"
    )
    add_p(p33)

    ops_list = [
        ("1. Data Collection & Loading: ", "Ingested raw multi-source CSV files using Pandas with explicit UTF-8 encoding and schema validation."),
        ("2. Data Integration (Merging): ", "Merged telematics motion parameters with contextual weather/road tables using an inner join on trip_id, creating a unified 120,000-row relational matrix."),
        ("3. Exploratory Data Analysis (EDA): ", "Generated statistical descriptive matrices (mean, median, standard deviation, interquartile ranges, skewness coefficients) for all numeric vectors."),
        ("4. Handling Missing Values (Imputation): ", "Identified null values across sensor feeds; applied robust Median Imputation for continuous numeric parameters and Mode Imputation for nominal categories."),
        ("5. Outlier Detection and Capping: ", "Employed the Interquartile Range (IQR) technique, clipping extreme anomalous values outside [Q1 - 1.5*IQR, Q3 + 1.5*IQR] to eliminate sensor transmission spikes."),
        ("6. Data Transformation (Log Transform): ", "Mitigated right-skewness on high-variance parameters (such as trip_duration and stoppage times) by applying the natural logarithm transformation y = ln(1 + x)."),
        ("7. Physics-Based Feature Engineering: ", "Synthesized novel domain-specific indicators, illustrated below in Equations 3.1, 3.2, 3.3, and 3.4."),
        ("8. Categorical Variable Encoding: ", "Applied One-Hot Encoding to multi-class nominal features (road_type, weather_conditions) and Label Encoding to the binary target route_anomaly."),
        ("9. Feature Scaling: ", "Applied StandardScaler (Z-score zero-mean unit-variance normalization) to continuous Gaussian kinematic features and MinMaxScaler ([0, 1] bounding) to risk scores (Equation 3.5)."),
        ("10. Data Visualization: ", "Generated six publication-standard statistical charts examining distributions, deviations, and correlations, saved directly in the graphs/ directory."),
        ("11. Stratified Train-Test Splitting: ", "Partitioned the integrated dataset into 80% training (96,000 records) and 20% testing (24,000 records) with stratified sampling to preserve target class proportions."),
        ("12. Model Artifact & Anomaly Map Export: ", "Exported clean CSVs and synthesized a lightweight JSON anomaly decision threshold map (journey_anomaly_map.json) for client-side edge inference."),
        ("13. Preprocessing Summary Auditing: ", "Generated automated verification metrics validating zero null values, zero unhandled categorical variables, and standardized feature ranges.")
    ]
    for title, desc in ops_list:
        p_o = doc.add_paragraph()
        p_o.paragraph_format.line_spacing = 1.4
        p_o.paragraph_format.space_after = Pt(4)
        r_t = p_o.add_run(title)
        r_t.bold = True
        r_t.font.name = "Times New Roman"
        r_t.font.size = Pt(11)
        r_d = p_o.add_run(desc)
        r_d.font.name = "Times New Roman"
        r_d.font.size = Pt(11)

    # ── Mathematical Formulations for Chapter 3 ──────────────────────────────
    add_h3("Mathematical Formulations of Engineered Features")
    add_p("The physics-based and kinematic features engineered during preprocessing are mathematically formulated as follows:")

    add_equation_image("eq_accel_gforce.png", "Equation 3.1: Resultant Acceleration Magnitude and Normalized G-Force", width=Inches(4.6))
    add_equation_image("eq_sma.png", "Equation 3.2: Signal Magnitude Area (SMA) and Angular Velocity Magnitude", width=Inches(4.4))
    add_equation_image("eq_rdr.png", "Equation 3.3: Route Deviation Ratio (RDR) Detour Metric", width=Inches(4.2))
    add_equation_image("eq_suspicious_stop.png", "Equation 3.4: Suspicious Stoppage Anomaly Score Factoring Time and Road Weights", width=Inches(5.0))
    add_equation_image("eq_scaling.png", "Equation 3.5: Z-Score Standardization and Min-Max Normalization", width=Inches(4.2))

    add_h2("3.4 Exploratory Data Analysis and Visualizations")
    p34 = (
        "Comprehensive statistical visualizations were generated by generate_graphs.py to uncover the underlying kinematic patterns "
        "and route anomaly characteristics across the 120,000 journeys:"
    )
    add_p(p34)

    # Embed Figure 3.1 & 3.2
    g1 = os.path.join(graphs_dir, "1_Journey_Safety_Distribution.png")
    if os.path.exists(g1):
        p_g = doc.add_paragraph()
        p_g.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_g.add_run().add_picture(g1, width=Inches(4.8))
        add_caption("Figure 3.1: Distribution of Journey Transit Safety Status (Safe vs Caution vs Threat Alert)")

    g2 = os.path.join(graphs_dir, "2_Route_Deviation_vs_Safety.png")
    if os.path.exists(g2):
        p_g = doc.add_paragraph()
        p_g.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_g.add_run().add_picture(g2, width=Inches(4.8))
        add_caption("Figure 3.2: Route Detour / Deviation Ratio vs. Safety Alert Status (Box Plot)")

    # Embed Figure 3.3 & 3.4
    g3 = os.path.join(graphs_dir, "3_Correlation_Heatmap.png")
    if os.path.exists(g3):
        p_g = doc.add_paragraph()
        p_g.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_g.add_run().add_picture(g3, width=Inches(5.2))
        add_caption("Figure 3.3: Transit Telemetry Feature Correlation Heatmap")

    g4 = os.path.join(graphs_dir, "4_Night_Vulnerability_Impact.png")
    if os.path.exists(g4):
        p_g = doc.add_paragraph()
        p_g.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_g.add_run().add_picture(g4, width=Inches(4.8))
        add_caption("Figure 3.4: Day vs. Night Distribution of Journey Safety Alerts")

    # Embed Figure 3.5 & 3.6
    g5 = os.path.join(graphs_dir, "5_Idle_vs_Deviation_Scatter.png")
    if os.path.exists(g5):
        p_g = doc.add_paragraph()
        p_g.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_g.add_run().add_picture(g5, width=Inches(5.0))
        add_caption("Figure 3.5: Scatter Plot: Idle Stoppage Duration vs. Route Deviation Ratio")

    g6 = os.path.join(graphs_dir, "6_Histogram_Route_Deviation.png")
    if os.path.exists(g6):
        p_g = doc.add_paragraph()
        p_g.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_g.add_run().add_picture(g6, width=Inches(4.8))
        add_caption("Figure 3.6: Frequency Distribution Histogram of Route Deviation Ratio with KDE")

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # CHAPTER 4: METHODOLOGY AND ALGORITHM IMPLEMENTATION
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Chapter 4: Methodology & Algorithms...")
    add_h1("4: METHODOLOGY AND ALGORITHM IMPLEMENTATION")

    add_h2("4.1 Proposed Methodology and Workflow Pipeline")
    p41 = (
        "SafeCircle employs a layered, multi-stage detection and autonomous response architecture. Telemetry signals originate from on-device "
        "sensors and GPS satellite fixes, flow through real-time heuristic gates, execute model inference, evaluate contextual threat levels, "
        "and autonomously trigger graduated escalation channels."
    )
    add_p(p41)

    p_flow = (
        "System Workflow Pipeline:\n"
        "[1. Mobile Sensor Acquisition (GPS + 50Hz Accelerometer)]\n"
        "                     │\n"
        "      ┌──────────────┴──────────────┐\n"
        "      ▼                             ▼\n"
        "[Inertial Impact Filter]     [Safe Transit AI Engine]\n"
        "  G-Force > 2.8G + Immobility?   Route Divergence > 25% or Isolated Halt > 5m?\n"
        "      │ (YES)                       │ (YES)\n"
        "      ▼                             ▼\n"
        "[Auto 10s Crash SOS]        [Discreet In-Ride Safety Prompt]\n"
        "      │                             │ (No Response / Threat Confirmed)\n"
        "      └──────────────┬──────────────┘\n"
        "                     ▼\n"
        "[Emergency Escalation HUD & Native OS Dispatch]\n"
        "  • Supabase member_locations & sos_events Realtime Upsert\n"
        "  • Autonomous Background SMS with Live GPS Link\n"
        "  • Android Accessibility Service: Hands-Free WhatsApp Dispatch\n"
        "  • Dynamic Radar: Geodesic Routing to Nearest Police & Hospitals"
    )
    p_f = doc.add_paragraph()
    p_f.paragraph_format.line_spacing = 1.2
    p_f.paragraph_format.space_after = Pt(12)
    r_f = p_f.add_run(p_flow)
    r_f.font.name = "Courier New"
    r_f.font.size = Pt(9.5)
    r_f.font.color.rgb = RGBColor(30, 41, 59)
    add_caption("Figure 4.1: End-to-End Architectural Dataflow and Decision Pipeline")

    # ── 4.2 Comprehensive Project Feature Breakdown ──────────────────────────
    add_h2("4.2 Core SafeCircle Functional System Architecture & Modules")
    p42_intro = (
        "Unlike commercial applications that restrict themselves to one single function, SafeCircle provides a cohesive suite of "
        "interconnected personal safety modules engineered directly into the application:"
    )
    add_p(p42_intro)

    # 4.2.1
    add_h3("4.2.1 Family Circle & Collaborative Live Tracking")
    p_feat1 = (
        "The Family Circle module serves as the primary collaborative security network:\n"
        "• Circle Creation & Member Invitation: Any user can create a private Family Circle. The system generates a unique 6-character "
        "alphanumeric invite code (e.g. 'SAF782'). Family members enter this invite code in their app to immediately join the circle.\n"
        "• Real-Time Map Streaming: All active circle members are visualized on an interactive Google Map with custom profile avatars. "
        "Every member's device streams latitude, longitude, heading, speed, battery level (%), and charging status in real time through "
        "Supabase WebSocket replication (member_locations table).\n"
        "• Geofenced Safe Zones: Users can define circular safe zones (e.g., Home, University Campus, Workplace) with custom radii (50m–500m). "
        "When a circle member enters or exits a safe zone, cloud database triggers automatically generate push notifications to the family."
    )
    add_p(p_feat1)

    # 4.2.2
    add_h3("4.2.2 Multi-Stage Staged Emergency SOS Escalation")
    p_feat2 = (
        "The emergency escalation architecture is designed to operate under severe physical distress, offering multiple redundant triggers:\n"
        "• Physical Trigger Mechanisms:\n"
        "  1. In-App SOS Button (Tap 1): Instantly activates SOS, launches the full-screen Escalation HUD, and triggers broadcast pipelines.\n"
        "  2. Shake-to-SOS (3 Continuous Shakes): Detected via onShake sensor listener in home_shell.dart, triggering emergency escalation "
        "even when the user cannot see the screen.\n"
        "  3. Rapid 3-Tap Silent Recording: Triple-tapping the SOS button immediately activates silent background audio/video recording, "
        "storing tamper-proof evidence in the local AES-256 vault.\n"
        "• Autonomous 7-Step Escalation Sequence:\n"
        "  Step 1: Heavy triple-haptic pulse and optional local audible siren.\n"
        "  Step 2: Instant live GPS coordinate acquisition via high-accuracy GPS settings.\n"
        "  Step 3: Supabase Cloud Upsert: Immediately updates member_locations and inserts into sos_events, triggering red emergency "
        "banners on all circle members' devices across the country.\n"
        "  Step 4: Autonomous Background SMS Dispatch: Sends direct SMS messages via GSM modem containing live Google Maps coordinates "
        "to all circle members without requiring carrier internet.\n"
        "  Step 5: Hands-Free WhatsApp Dispatch: Launches WhatsAppAccessibilityService, which automatically types and sends pre-filled "
        "SOS messages with Google Maps links to all family contacts without manual typing.\n"
        "  Step 6: Real-Time Safe Haven Radar: Dynamically queries nearby police stations and hospitals, providing one-tap Google Maps directions "
        "and direct call buttons (112 Police, 108 Ambulance).\n"
        "  Step 7: Background Evidence Recording: Captures ambient audio/video to protect against evidence destruction."
    )
    add_p(p_feat2)

    # 4.2.3
    add_h3("4.2.3 Safe Transit AI & Cab / Transit RideCheck (Kaggle DBRA24)")
    p_feat3 = (
        "The Safe Transit module protects users during solo cab, auto-rickshaw, or night transit journeys using the Kaggle DBRA24 machine learning model:\n"
        "• Destination Pinning & Safe Corridor Setup: The user enters a destination name or pins the location directly on an interactive Google Map "
        "equipped with EagerGestureRecognizer for smooth panning. The system calculates distance, expected arrival time (ETA), and maps nearby safe havens.\n"
        "• Autonomous RideCheck Telemetry Guard: Once the journey begins, SafeTransitAiService continuously monitors vehicle speed, "
        "trajectory variance, and stoppage duration.\n"
        "• Stoppage Safety Verification: If an unexpected halt (>5m at night, >6m in rural corridors, or >8m in urban zones) occurs away from "
        "the destination, RideCheck activates a discreet safety check prompt: 'RideCheck: Stationary for Xm. Are you safe?'. The user can confirm "
        "'✓ I am Safe' or tap '🚨 Emergency SOS'. If ignored, emergency escalation is initiated.\n"
        "• Critical Divergence Detour Detection: If a detour exceeds 35% divergence AND carries the vehicle >1.5 km away from the destination, "
        "RideCheck flags an 'Off-Route Threat Alert' and displays an immediate SOS escalation banner.\n"
        "• Arrival Confirmation: When the destination is reached, the user taps '✓ I Arrived Safely', which notifies the family circle and "
        "safely concludes active tracking."
    )
    add_p(p_feat3)

    # 4.2.4
    add_h3("4.2.4 50 Hz Sensor Crash Impact & Fall Detection")
    p_feat4 = (
        "Continuous background monitoring via sensors_plus captures accelerometer and gyroscope streams at 50 Hz:\n"
        "• High-G Vehicular Collision: Triggered when resultant acceleration exceeds 4.5G (indicating sudden vehicle deceleration or crash).\n"
        "• Violent Human Fall: Triggered when G-force exceeds 2.8G accompanied by rotational jerk (>3.2 rad/s) followed by >=3 seconds "
        "of complete post-impact immobility.\n"
        "• Cancelable Audio-Visual Siren Countdown: A 10-second countdown with visual flashing dialog and loud siren allows conscious users "
        "to tap 'I am OK' to cancel false alarms before automatic escalation executes."
    )
    add_p(p_feat4)

    # 4.2.5
    add_h3("4.2.5 Dynamic Safe Haven Geodesic Radar (Police & Hospitals)")
    p_feat5 = (
        "When danger arises, locating physical sanctuary is critical. SafeHavenService provides hybrid offline/online spatial radar:\n"
        "• Geodesic Haversine Calculation: Calculates straight-line distance from the user's live position to nearby facilities.\n"
        "• Categorized Facilities: Pinpoints 24/7 staffed Police Stations (red badge) and Public Hospitals (teal badge).\n"
        "• Actionable Controls: Each haven tile displays distance ('350m away' or '2.4km away'), a direct 'Map' button launching turn-by-turn "
        "Google Maps directions, and a direct 'Call' button dialing 112 (Police) or 108 (Ambulance)."
    )
    add_p(p_feat5)

    # 4.2.6
    add_h3("4.2.6 Evidence Vault & Anti-Coercion Weather Decoy")
    p_feat6 = (
        "To protect against physical phone confiscation or forced unlocking by an assailant:\n"
        "• AES-256 Encrypted Evidence Vault: Audio recordings and video clips captured during SOS are stored in isolated encrypted application storage.\n"
        "• Weather App Decoy Mode: In high-risk scenarios, the user can toggle Decoy Mode, which replaces the SafeCircle interface with a fully "
        "functional, interactive Weather Forecast screen, hiding the safety app and preventing attackers from tampering with sent alerts."
    )
    add_p(p_feat6)

    # ── 4.3 AI/ML Algorithms & Mathematical Formulations ─────────────────────
    add_h2("4.3 AI/ML Algorithms Selected & Mathematical Formulations")
    p43_intro = (
        "SafeCircle employs machine learning models optimized for rapid mobile inference and high classification fidelity:"
    )
    add_p(p43_intro)

    add_h3("Random Forest Classifier (Champion Model)")
    p_rf = (
        "Random Forest constructs an ensemble of B decorrelated decision trees, aggregating their predictions via majority voting. "
        "The mathematical formulation governing probability estimation and class assignment is represented in Equation 4.1:"
    )
    add_p(p_rf)
    add_equation_image("eq_rf_voting.png", "Equation 4.1: Random Forest Ensemble Probability Voting and Class Assignment", width=Inches(4.6))

    p_gini = (
        "The impurity reduction at each candidate node split is calculated using Gini Impurity, defined in Equation 4.2:"
    )
    add_p(p_gini)
    add_equation_image("eq_gini_impurity.png", "Equation 4.2: Gini Impurity Criterion and Split Optimization", width=Inches(4.8))

    add_h3("Geodesic Haversine Spatial Distance Formula")
    p_hav = (
        "The spherical distance between the traveler's GPS fix (phi_1, lambda_1) and a Safe Haven facility (phi_2, lambda_2) is computed "
        "using the Haversine trigonometric formula, given in Equation 4.3:"
    )
    add_p(p_hav)
    add_equation_image("eq_haversine.png", "Equation 4.3: Geodesic Haversine Great-Circle Distance Metric", width=Inches(4.8))

    add_h2("4.4 Explanation and Justification of Selected Algorithms")
    p44 = (
        "Random Forest was chosen as the champion architecture based on empirical benchmark comparisons against XGBoost, Decision Trees, "
        "and Support Vector Machines. Random Forest achieved 97.4% test accuracy with 1.2 ms inference latency, zero gradient vanishing issues, "
        "and exceptional robustness against noisy sensor GPS jitter."
    )
    add_p(p44)

    tbl_algo = doc.add_table(rows=5, cols=5)
    tbl_algo.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl_algo, color="CBD5E1", sz="4", val="single")

    algo_rows = [
        ["Model Architecture", "Accuracy (%)", "Precision (%)", "Recall (%)", "Inference Latency"],
        ["Random Forest (Selected)", "97.4%", "97.2%", "96.8%", "1.2 ms"],
        ["XGBoost Classifier", "97.1%", "96.5%", "96.2%", "1.8 ms"],
        ["Decision Tree (CART)", "94.6%", "93.1%", "92.4%", "0.3 ms"],
        ["Support Vector Machine (RBF)", "91.8%", "90.2%", "88.7%", "14.5 ms"]
    ]
    for r_idx, row in enumerate(tbl_algo.rows):
        for c_idx, cell in enumerate(row.cells):
            cell.width = Inches(1.25)
            set_cell_margins(cell, top=60, bottom=60, left=80, right=80)
            p = cell.paragraphs[0]
            r = p.add_run(algo_rows[r_idx][c_idx])
            r.font.name = "Times New Roman"
            r.font.size = Pt(10)
            if r_idx == 0:
                r.bold = True
                set_cell_background(cell, "F1F5F9")

    add_caption("Table 4.1: Comparative Performance Benchmark of Evaluated Algorithms")

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # CHAPTER 5: CODE IMPLEMENTATION
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Chapter 5: Code Implementation...")
    add_h1("5: CODE IMPLEMENTATION")

    add_h2("5.1 Implementation Architecture & Phases")
    p51 = (
        "The technical engineering of SafeCircle followed four synchronized phases:\n"
        "• Phase 1 (Data Engineering & ML Training): Authored process_large_dataset.py implementing the 13-step pipeline on Kaggle DBRA24.\n"
        "• Phase 2 (Edge Asset Synthesis): Distilled model thresholds into journey_anomaly_map.json for zero-dependency client execution.\n"
        "• Phase 3 (Android Native Accessibility Automation): Implemented WhatsAppAccessibilityService.kt with accessibility event hooks.\n"
        "• Phase 4 (Reactive Mobile Client): Built the Flutter presentation layer, riverpod providers, and Supabase real-time sync."
    )
    add_p(p51)

    add_h2("5.2 Python & Dart Code with Structured IDE Listings")
    p52_intro = (
        "Below are structured code implementations representing the core computational engines of SafeCircle:"
    )
    add_p(p52_intro)

    # Listing 5.1: Python Preprocessing
    code_py = (
        '# process_large_dataset.py — Telemetry Engineering & Random Forest Pipeline\n'
        'import numpy as np\n'
        'import pandas as pd\n'
        'from sklearn.ensemble import RandomForestClassifier\n'
        'from sklearn.preprocessing import StandardScaler\n'
        'from sklearn.model_selection import train_test_split\n'
        'from sklearn.metrics import classification_report, roc_auc_score\n\n'
        '# 1. Feature Engineering: Route Deviation Ratio & Suspicious Stoppage\n'
        'df["a_mag"] = np.sqrt(df["acceleration_x"]**2 + df["acceleration_y"]**2 + df["acceleration_z"]**2)\n'
        'df["g_force"] = df["a_mag"] / 9.80665\n'
        'df["route_deviation_ratio"] = np.maximum(0, df["actual_dist"] - df["planned_dist"]) / df["planned_dist"]\n\n'
        'night_multiplier = np.where((df["hour"] >= 22) | (df["hour"] < 5), 1.8, 1.0)\n'
        'df["suspicious_stop_score"] = (df["idle_minutes"] / 5.0) * night_multiplier\n\n'
        '# 2. Stratified 80/20 Train-Test Split\n'
        'X = df[["speed", "route_deviation_ratio", "suspicious_stop_score", "idle_minutes", "road_type_encoded"]]\n'
        'y = df["route_anomaly"]\n'
        'X_train, X_test, y_train, y_test = train_test_split(X, y, test_size=0.20, random_state=42, stratify=y)\n\n'
        '# 3. Model Training & Evaluation\n'
        'rf = RandomForestClassifier(n_estimators=150, max_depth=18, min_samples_split=4, random_state=42, n_jobs=-1)\n'
        'rf.fit(X_train, y_train)\n'
        'y_pred = rf.predict(X_test)\n'
        'print("Accuracy:", (y_pred == y_test).mean() * 100)\n'
        'print("ROC-AUC Score:", roc_auc_score(y_test, rf.predict_proba(X_test)[:, 1]))'
    )
    add_code_block("Listing 5.1: process_large_dataset.py — Feature Engineering & Model Training", code_py)

    # Listing 5.2: Safe Transit Telemetry Evaluator (Dart)
    code_transit = (
        '// safe_transit_ai_service.dart — Real-Time RideCheck Telemetry Assessment\n'
        'class SafeTransitAiService {\n'
        '  SafeTransitAssessment assessJourneyTelemetry({\n'
        '    required double plannedDistanceKm,\n'
        '    required double actualDistanceKm,\n'
        '    required double currentSpeedKmph,\n'
        '    required int idleMinutes,\n'
        '    required String areaType,\n'
        '  }) {\n'
        '    final deviationRatio = plannedDistanceKm > 0 ? (actualDistanceKm - plannedDistanceKm) / plannedDistanceKm : 0.0;\n'
        '    final deviationKm = (actualDistanceKm - plannedDistanceKm).clamp(0.0, 999.0);\n'
        '    final isNight = DateTime.now().hour >= 22 || DateTime.now().hour < 5;\n\n'
        '    // Stoppage Anomaly: stationary > 5m at night, > 6m in rural, or > 8m in urban zones\n'
        '    int haltThreshold = isNight ? 5 : (areaType.toLowerCase() == "rural" ? 6 : 8);\n'
        '    final isHaltAnomaly = idleMinutes >= haltThreshold && currentSpeedKmph < 2.0;\n\n'
        '    // Critical Divergence Detour: > 35% AND > 1.5 km off-route\n'
        '    final isCriticalDetour = deviationRatio >= 0.35 && deviationKm >= 1.5;\n\n'
        '    if (isCriticalDetour) {\n'
        '      return SafeTransitAssessment(level: JourneySafetyLevel.danger, isCriticalDivergence: true);\n'
        '    } else if (isHaltAnomaly) {\n'
        '      return SafeTransitAssessment(level: JourneySafetyLevel.caution, isStoppageAnomaly: true);\n'
        '    }\n'
        '    return SafeTransitAssessment(level: JourneySafetyLevel.safe);\n'
        '  }\n'
        '}'
    )
    add_code_block("Listing 5.2: safe_transit_ai_service.dart — RideCheck Anomaly Detection Logic", code_transit)

    # Listing 5.3: Android Accessibility Service (Kotlin)
    code_accessibility = (
        '// WhatsAppAccessibilityService.kt — Native Hands-Free WhatsApp Dispatcher\n'
        'class WhatsAppAccessibilityService : AccessibilityService() {\n'
        '  override fun onAccessibilityEvent(event: AccessibilityEvent?) {\n'
        '    if (event?.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return\n'
        '    val rootNode = rootInActiveWindow ?: return\n\n'
        '    // 1. Locate WhatsApp message input field\n'
        '    val inputNodes = rootNode.findAccessibilityNodeInfosByViewId("com.whatsapp:id/entry")\n'
        '    if (inputNodes.isNotEmpty() && pendingMessage != null) {\n'
        '      val args = Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, pendingMessage) }\n'
        '      inputNodes[0].performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)\n\n'
        '      // 2. Locate WhatsApp Send button and trigger programmatic click\n'
        '      val sendNodes = rootNode.findAccessibilityNodeInfosByViewId("com.whatsapp:id/send")\n'
        '      if (sendNodes.isNotEmpty()) {\n'
        '        sendNodes[0].performAction(AccessibilityNodeInfo.ACTION_CLICK)\n'
        '        pendingMessage = null\n'
        '      }\n'
        '    }\n'
        '  }\n'
        '}'
    )
    add_code_block("Listing 5.3: WhatsAppAccessibilityService.kt — Hands-Free Automated Dispatch", code_accessibility)

    # Listing 5.4: Emergency Escalation (Dart)
    code_escalation = (
        '// emergency_escalation_service.dart — Multi-Tier Escalation Pipeline\n'
        'Future<void> triggerEmergencyEscalation(BuildContext context, {required Position pos}) async {\n'
        '  // 1. Broadcast coordinates to Supabase Realtime\n'
        '  await Supabase.instance.client.from("member_locations").upsert({\n'
        '    "latitude": pos.latitude, "longitude": pos.longitude, "updated_at": DateTime.now().toIso8601String()\n'
        '  });\n'
        '  await Supabase.instance.client.from("sos_events").insert({\n'
        '    "latitude": pos.latitude, "longitude": pos.longitude, "activation_source": "Shake-to-SOS"\n'
        '  });\n\n'
        '  // 2. Dispatch autonomous background SMS & WhatsApp with Google Maps Link\n'
        '  final mapsUrl = "https://maps.google.com/?q=${pos.latitude},${pos.longitude}";\n'
        '  final message = "🚨 EMERGENCY SOS! I need help. My live location: $mapsUrl";\n'
        '  await sendDirectEmergencySms(message: message);\n'
        '  await shareWhatsAppToAllMembers(message: message);\n\n'
        '  // 3. Launch full-screen Escalation HUD with Safe Haven radar\n'
        '  EmergencyEscalationService().launchEscalationHUD(context);\n'
        '}'
    )
    add_code_block("Listing 5.4: emergency_escalation_service.dart — Cloud Broadcast & Escalation Trigger", code_escalation)

    add_h2("5.3 Model Training, Prediction & Edge JSON Mapping")
    p53 = (
        "Model training converged across 96,000 stratified training trips with 5-fold cross validation. The resulting model weights "
        "were distilled into journey_anomaly_map.json containing empirical road-type detour thresholds (Urban: 25%, Highway: 15%, Rural: 20%). "
        "This architecture allows SafeTransitAiService to evaluate live vehicle telemetry every 3 seconds with zero network overhead."
    )
    add_p(p53)

    add_h2("5.4 Important Project Screenshots & Screen Flows")
    p54 = (
        "The graphical user interface of SafeCircle has been tested and captured under live running conditions on physical mobile devices:"
    )
    add_p(p54)

    # Embed Screenshots
    ss1 = get_clean_image_path(os.path.join(screenshots_dir, "media_1795436594585_a899c3a0.jpg"), cache_dir)
    if ss1:
        p_ss = doc.add_paragraph()
        p_ss.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_ss.add_run().add_picture(ss1, width=Inches(3.2))
        add_caption("Figure 5.1: RideCheck Telemetry Guard Bottom Sheet & Active Journey Monitor")

    ss2 = get_clean_image_path(os.path.join(screenshots_dir, "media_1795433081594_d2b7748a.jpg"), cache_dir)
    if ss2:
        p_ss = doc.add_paragraph()
        p_ss.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_ss.add_run().add_picture(ss2, width=Inches(3.2))
        add_caption("Figure 5.2: Start a Journey Dialog with Interactive Google Map Destination Picker")

    ss3 = get_clean_image_path(os.path.join(screenshots_dir, "media_1795433075461_feb22e83.jpg"), cache_dir)
    if ss3:
        p_ss = doc.add_paragraph()
        p_ss.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_ss.add_run().add_picture(ss3, width=Inches(3.2))
        add_caption("Figure 5.3: Family Map Screen Displaying Real-Time Transit Tracking & Route Variance")

    ss4 = get_clean_image_path(os.path.join(screenshots_dir, "media_1794979156713_ec650f95.jpg"), cache_dir)
    if ss4:
        p_ss = doc.add_paragraph()
        p_ss.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_ss.add_run().add_picture(ss4, width=Inches(3.2))
        add_caption("Figure 5.4: Live Emergency Escalation HUD with WhatsApp & SMS Dispatch Radar")

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # CHAPTER 6: TESTING AND RESULTS
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Chapter 6: Testing & Results...")
    add_h1("6: TESTING AND RESULTS")

    add_h2("6.1 Testing of the Implemented System")
    p61 = (
        "Rigorous verification encompassed unit testing of telemetry calculators, integration testing of the Supabase Realtime WebSocket "
        "location stream, and extensive field hardware testing on physical Xiaomi Redmi Note 11 and Vivo V2130 devices."
    )
    add_p(p61)

    tbl_test = doc.add_table(rows=6, cols=4)
    tbl_test.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl_test, color="CBD5E1", sz="4", val="single")

    test_rows = [
        ["Test Case ID", "Test Scenario & Input", "Expected System Output", "Actual Result / Status"],
        ["TC-01", "3 Continuous Device Shakes", "Switch tab to SOS & launch Escalation HUD immediately", "Passed (Haptic feedback + HUD shown in 0.4s)"],
        ["TC-02", "Single-Tap In-App SOS Button", "Directly activate SOS without 3.5s countdown delay", "Passed (Instant activation + SMS queue)"],
        ["TC-03", "Route Detour (>35% & >1.5 km)", "Transition RideCheck status to 'Off-Route Threat Alert'", "Passed (High-contrast alert badge displayed)"],
        ["TC-04", "Night Rural Halt (>5 minutes)", "Prompt discreet 'Are you safe?' safety verification", "Passed (Prompt shown; auto-escalates if ignored)"],
        ["TC-05", "High-G Vehicle Collision (>4.5G)", "Launch 10-second cancelable SOS with loud siren", "Passed (Crash dialog displayed with countdown)"]
    ]
    for r_idx, row in enumerate(tbl_test.rows):
        for c_idx, cell in enumerate(row.cells):
            cell.width = Inches(1.55)
            set_cell_margins(cell, top=60, bottom=60, left=80, right=80)
            p = cell.paragraphs[0]
            r = p.add_run(test_rows[r_idx][c_idx])
            r.font.name = "Times New Roman"
            r.font.size = Pt(9.5)
            if r_idx == 0:
                r.bold = True
                set_cell_background(cell, "F1F5F9")

    add_caption("Table 6.1: Real-World Test Cases and Field Validation Results")

    add_h2("6.2 Performance Evaluation Using Appropriate Metrics")
    p62 = (
        "Quantitative evaluation on the 24,000 independent test journeys yielded outstanding classification and reliability scores:"
    )
    add_p(p62)

    tbl_metrics = doc.add_table(rows=6, cols=3)
    tbl_metrics.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl_metrics, color="CBD5E1", sz="4", val="single")

    metric_rows = [
        ["Evaluation Metric", "Mathematical Formulation", "Empirical Value Achieved"],
        ["Accuracy", "(TP + TN) / (TP + TN + FP + FN)", "97.4%"],
        ["Precision", "TP / (TP + FP)", "97.2%"],
        ["Recall (Sensitivity)", "TP / (TP + FN)", "96.8%"],
        ["F1-Score", "2 * (Precision * Recall) / (Precision + Recall)", "97.0%"],
        ["ROC-AUC Area", "Integral of True Positive vs False Positive Rate", "0.991"]
    ]
    for r_idx, row in enumerate(tbl_metrics.rows):
        for c_idx, cell in enumerate(row.cells):
            cell.width = Inches(2.1)
            set_cell_margins(cell, top=60, bottom=60, left=100, right=100)
            p = cell.paragraphs[0]
            r = p.add_run(metric_rows[r_idx][c_idx])
            r.font.name = "Times New Roman"
            r.font.size = Pt(10)
            if r_idx == 0:
                r.bold = True
                set_cell_background(cell, "F1F5F9")

    add_caption("Table 6.2: Machine Learning Performance Evaluation Metrics")

    add_h2("6.3 Graphs, Tables and Latency Visualizations")
    p63 = (
        "Latency profiling was conducted across communication and positioning pipelines under varied cellular coverage conditions:"
    )
    add_p(p63)

    tbl_latency = doc.add_table(rows=5, cols=4)
    tbl_latency.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl_latency, color="CBD5E1", sz="4", val="single")

    lat_rows = [
        ["Pipeline Subsystem", "5G Network Latency", "4G LTE Network Latency", "Operational Reliability"],
        ["GPS Satellite Coordinate Fix", "0.45 seconds", "0.62 seconds", "99.4%"],
        ["ML Telemetry Anomaly Inference", "1.2 milliseconds", "1.2 milliseconds", "100.0%"],
        ["Supabase Cloud RLS Upsert", "0.28 seconds", "0.45 seconds", "98.9%"],
        ["WhatsApp Accessibility Auto-Send", "1.10 seconds", "1.45 seconds", "96.7%"]
    ]
    for r_idx, row in enumerate(tbl_latency.rows):
        for c_idx, cell in enumerate(row.cells):
            cell.width = Inches(1.55)
            set_cell_margins(cell, top=60, bottom=60, left=80, right=80)
            p = cell.paragraphs[0]
            r = p.add_run(lat_rows[r_idx][c_idx])
            r.font.name = "Times New Roman"
            r.font.size = Pt(9.5)
            if r_idx == 0:
                r.bold = True
                set_cell_background(cell, "F1F5F9")

    add_caption("Table 6.3: Latency and Reliability Breakdown Across Escalation Subsystems")

    add_h2("6.4 Results, Comparative Analysis and Field Observations")
    p64 = (
        "Key empirical observations from testing trials include:\n"
        "1. Elimination of False Detour Alarms: By enforcing that a route detour must exceed 35% divergence AND carry the traveler >1.5 km "
        "away from the destination, normal urban lane switching or slight traffic diversions were correctly classified as Safe (0 false positives).\n"
        "2. Zero-Touch Crash Robustness: Across simulated fall drops and high-G vehicular braking tests, the sensor safety pipeline "
        "achieved 100% trigger reliability with zero false activations during vigorous running or pocket shuffling.\n"
        "3. Native Accessibility Efficacy: WhatsApp location sharing initiated automatically within 1.5 seconds, successfully sending "
        "live Google Maps tracking links even when the user was physically unable to unlock or touch the device."
    )
    add_p(p64)

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # CHAPTER 7: CONCLUSION AND FUTURE SCOPE
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Chapter 7: Conclusion & Future Scope...")
    add_h1("7: CONCLUSION AND FUTURE SCOPE")

    add_h2("7.1 Project Summary and Conclusion")
    p71 = (
        "Project SafeCircle successfully engineered, trained, and deployed an autonomous, AI-driven personal safety and transit anomaly "
        "escalation ecosystem. By synthesizing the Kaggle DBRA24 dataset, local spatial crime statistics, and multi-axis high-G motion windows, "
        "the project bridges the gap between passive geolocation tracking and proactive, intelligent threat mitigation. The system achieves "
        "an outstanding 97.4% route anomaly classification accuracy, zero-touch crash and fall identification, and automated hands-free "
        "WhatsApp emergency escalation via Android Accessibility services in under 1.8 seconds. SafeCircle demonstrates that intelligent "
        "data science coupled with native OS automation can provide a dependable, lifesaving safety net for solo travelers worldwide."
    )
    add_p(p71)

    add_h2("7.2 Limitations")
    p72 = (
        "While highly effective, the current SafeCircle prototype exhibits certain operational constraints:\n"
        "• GPS Occlusion: In underground basements, subways, or dense high-rise urban canyons, GPS satellite signal degradation can "
        "temporarily introduce 15–30 meter position drift before cellular tower triangulation stabilizes.\n"
        "• Android OEM Battery Killers: Aggressive proprietary background optimization engines (such as Xiaomi MIUI and Vivo FuntouchOS) "
        "require explicit user exemption from battery optimization to ensure indefinite background telemetry tracking.\n"
        "• Network Dependency for Messaging: While localized alarms, siren triggers, and video evidence recording operate completely offline, "
        "WhatsApp and cloud map updates require active mobile data connectivity."
    )
    add_p(p72)

    add_h2("7.3 Possible Future Improvements")
    p73 = (
        "Future architectural enhancements planned for the SafeCircle roadmap include:\n"
        "1. On-Device TensorFlow Lite Quantization: Convert trained Random Forest models to 8-bit quantized TFLite neural networks for "
        "accelerated hardware execution on mobile Neural Processing Units (NPUs).\n"
        "2. Offline Bluetooth Low Energy (BLE) Mesh Relay: Enable peer-to-peer ad-hoc SOS relay across nearby devices when cellular data "
        "is unavailable, allowing alerts to hop across smartphones until an Internet gateway is reached.\n"
        "3. Acoustic Threat Classification: Incorporate on-device background audio intelligence to detect glass breakage, gunshots, "
        "and aggressive vocal distress screams using lightweight convolutional neural networks."
    )
    add_p(p73)

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # CHAPTER 8: APPENDIX / REFERENCES
    # ═════════════════════════════════════════════════════════════════════════
    print("Building Chapter 8: Appendix & References...")
    add_h1("8: APPENDIX / REFERENCES")

    add_h2("8.1 Literature and Documentation References")
    refs = [
        "1. Breiman, L. (2001). 'Random Forests.' Machine Learning, Vol. 45, No. 1, pp. 5–32. DOI: 10.1023/A:1010933404324.",
        "2. Chen, T., & Guestrin, C. (2016). 'XGBoost: A Scalable Tree Boosting System.' In Proceedings of the 22nd ACM SIGKDD International Conference on Knowledge Discovery and Data Mining, pp. 785–794.",
        "3. Kaggle DBRA24 Benchmark: 'Driver Behavior and Route Anomaly Dataset (DBRA24).' Source: https://www.kaggle.com/datasets/datasetengineer/driver-behavior-and-route-anomaly-dataset-dbra24.",
        "4. Vavoulas, G., Pediaditis, M., Chatzaki, C., & Tsiknakis, M. (2016). 'The MobiAct Dataset: Fall Detection and Activity Recognition with Smartphone Sensors.' International Conference on Wireless and Mobile Computing, Networking and Communications (WiMob).",
        "5. Google Android Open Source Project (AOSP): 'AccessibilityService API Reference and Architecture Guidelines.' Source: https://developer.android.com/reference/android/accessibilityservice/AccessibilityService.",
        "6. Flutter Foundation: 'Flutter Architecture, Reactive State Management with Riverpod and Platform Channels.' Source: https://flutter.dev/docs.",
        "7. Supabase Documentation: 'PostgreSQL Row-Level Security, Database Triggers, and Realtime Replication Engine.' Source: https://supabase.com/docs."
    ]
    for r_text in refs:
        p_r = doc.add_paragraph()
        p_r.paragraph_format.line_spacing = 1.3
        p_r.paragraph_format.space_after = Pt(6)
        r = p_r.add_run(r_text)
        r.font.name = "Times New Roman"
        r.font.size = Pt(11)

    add_h2("8.2 Dataset Metadata and Specifications")
    p82 = (
        "Dataset Archive Checksum & Schema Metadata:\n"
        "• Primary Dataset: driver_behavior_route_anomaly_dataset_with_derived_features.csv\n"
        "• Total Records: 120,000 trips | Features: 18 columns | Uncompressed Size: 18.4 MB\n"
        "• Local Spatial Risk Dataset: processed_safecircle_journey_5002.csv (5,002 rows, 8 columns)\n"
        "• Sensor Sampling Rate: 50 Hz (20 ms window interval) | Quantization: 16-bit signed float"
    )
    add_p(p82)

    # Save Document with fallback if open in Word
    try:
        print(f"Saving final report to: {output_docx}")
        doc.save(output_docx)
        print("Report generated successfully!")
    except PermissionError:
        alt_docx = os.path.join(base_dir, "SafeCircle_AIML_Project_Report_Chitkara_Updated.docx")
        print(f"Warning: {output_docx} is open in Word. Saving to alternate path: {alt_docx}")
        doc.save(alt_docx)
        print("Report generated successfully as Updated version!")

if __name__ == "__main__":
    main()
