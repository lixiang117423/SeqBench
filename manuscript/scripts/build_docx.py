#!/usr/bin/env python3
"""Convert manuscript/SeqBench_iMeta_Manuscript.md into a styled iMeta Word DOCX.

Features:
  - A4 page geometry (21.0 x 29.7 cm, 2.54 cm margins)
  - Justified prose, bullets, figure legends, and references (WD_ALIGN_PARAGRAPH.JUSTIFY)
  - Embedded 600 DPI Figures (Graphical Abstract + Figures 1-4) paired cleanly above legends
  - True italic species names & statistical symbols, bold emphasis, inline code, styled tables
  - Zero leaked Markdown syntax and zero embedded supplementary tables
"""

from __future__ import annotations

import re
from pathlib import Path

from PIL import Image
from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml import OxmlElement, parse_xml
from docx.oxml.ns import nsdecls
from docx.shared import Cm, Pt, RGBColor

REPO_ROOT = Path(__file__).resolve().parents[2]
MANUSCRIPT_MD = REPO_ROOT / "manuscript" / "SeqBench_iMeta_Manuscript.md"
MANUSCRIPT_DOCX = REPO_ROOT / "manuscript" / "SeqBench_iMeta_Manuscript.docx"
FIGURES_DIR = REPO_ROOT / "manuscript" / "figures"

TOKEN_RE = re.compile(r"(\*\*[^*]+\*\*|\*[^*\n]+\*|`[^`]+`)")

# 图注前缀 -> 对应高清嵌入图件（均位于 manuscript/figures/）
FIGURE_EMBED_MAP: list[tuple[str, str]] = [
    ("**Graphical Abstract.", "Graphical_Abstract.png"),
    ("**Figure 1.", "Figure1_Architecture_Workflow.png"),
    ("**Figure 2.", "Figure2_Benchmark.png"),
    ("**Figure 3.", "Figure3_AtWRKY_SeqLogo_ProtParam.png"),
    ("**Figure 4.", "Figure4_AtWRKY_Tree_Domain_GeneStructure.png"),
]

LEFT_ALIGN_PREFIXES = (
    "**Running Title:**",
    "**Author:**",
    "**Affiliation:**",
    "**\\*Correspondence:**",
    "¹ ",
    "Xiang Li,",
    "Email:",
    "Repository and Issue Tracker:",
    "**Part A",
    "**Part B",
)


def set_cell_shading(cell, fill_hex: str) -> None:
    shading = parse_xml(f'<w:shd {nsdecls("w")} w:fill="{fill_hex}"/>')
    cell._tc.get_or_add_tcPr().append(shading)


def set_table_borders(table) -> None:
    tblPr = table._tbl.tblPr
    borders = parse_xml(
        f'<w:tblBorders {nsdecls("w")}>'
        '<w:top w:val="single" w:sz="8" w:space="0" w:color="374151"/>'
        '<w:bottom w:val="single" w:sz="8" w:space="0" w:color="374151"/>'
        '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="D1D5DB"/>'
        '<w:left w:val="none"/><w:right w:val="none"/><w:insideV w:val="none"/>'
        "</w:tblBorders>"
    )
    tblPr.append(borders)


def add_formatted_runs(
    p,
    text: str,
    base_font: str = "Times New Roman",
    base_size: float = 11.0,
    base_bold: bool = False,
    base_italic: bool = False,
) -> None:
    clean_text = text.replace(r"\*", "\uE000").replace(r"\_", "\uE001")
    pos = 0
    for m in TOKEN_RE.finditer(clean_text):
        if m.start() > pos:
            r = p.add_run(clean_text[pos : m.start()].replace("\uE000", "*").replace("\uE001", "_"))
            r.font.name = base_font
            r.font.size = Pt(base_size)
            r.bold = base_bold
            r.italic = base_italic
        tok = m.group(0)
        if tok.startswith("**") and tok.endswith("**"):
            add_formatted_runs(p, tok[2:-2], base_font=base_font, base_size=base_size, base_bold=True, base_italic=base_italic)
        elif tok.startswith("*") and tok.endswith("*"):
            add_formatted_runs(p, tok[1:-1], base_font=base_font, base_size=base_size, base_bold=base_bold, base_italic=True)
        elif tok.startswith("`") and tok.endswith("`"):
            r = p.add_run(tok[1:-1].replace("\uE000", "*").replace("\uE001", "_"))
            r.font.name = "Courier New"
            r.font.size = Pt(max(8.5, base_size - 1.0))
            r.bold = base_bold
            r.italic = base_italic
        pos = m.end()
    if pos < len(clean_text):
        r = p.add_run(clean_text[pos:].replace("\uE000", "*").replace("\uE001", "_"))
        r.font.name = base_font
        r.font.size = Pt(base_size)
        r.bold = base_bold
        r.italic = base_italic


def compute_fit_width_cm(img_path: Path, max_w_cm: float = 15.6, max_h_cm: float = 19.0) -> float:
    with Image.open(img_path) as im:
        w_px, h_px = im.size
    aspect = w_px / max(1, h_px)
    h_at_max_w = max_w_cm / aspect
    if h_at_max_w <= max_h_cm:
        return max_w_cm
    return max_h_cm * aspect


def parse_table_alignments(sep_cells: list[str]) -> list[WD_ALIGN_PARAGRAPH]:
    aligns: list[WD_ALIGN_PARAGRAPH] = []
    for cell in sep_cells:
        c = cell.strip()
        if c.startswith(":") and c.endswith(":"):
            aligns.append(WD_ALIGN_PARAGRAPH.CENTER)
        elif c.endswith(":"):
            aligns.append(WD_ALIGN_PARAGRAPH.RIGHT)
        else:
            aligns.append(WD_ALIGN_PARAGRAPH.LEFT)
    return aligns


def build_docx() -> None:
    doc = Document()
    for sec in doc.sections:
        sec.page_width = Cm(21.0)
        sec.page_height = Cm(29.7)
        sec.top_margin = Cm(2.54)
        sec.bottom_margin = Cm(2.54)
        sec.left_margin = Cm(2.54)
        sec.right_margin = Cm(2.54)

    normal = doc.styles["Normal"]
    normal.font.name = "Times New Roman"
    normal.font.size = Pt(11)
    normal.paragraph_format.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
    normal.paragraph_format.line_spacing = 1.45
    normal.paragraph_format.space_after = Pt(6)

    lines = MANUSCRIPT_MD.read_text(encoding="utf-8").splitlines()
    in_figure_section = False
    embedded_count = 0
    i = 0

    while i < len(lines):
        line = lines[i].rstrip()
        stripped = line.strip()

        if not stripped or stripped == "---":
            i += 1
            continue

        # Markdown Table
        if stripped.startswith("|") and stripped.endswith("|"):
            table_lines: list[str] = []
            while i < len(lines) and lines[i].strip().startswith("|") and lines[i].strip().endswith("|"):
                table_lines.append(lines[i].strip())
                i += 1
            rows_data: list[list[str]] = []
            col_aligns: list[WD_ALIGN_PARAGRAPH] = []
            for tl in table_lines:
                cells = [c.strip() for c in tl.strip("|").split("|")]
                if all(re.fullmatch(r":?-+:?", c) for c in cells):
                    col_aligns = parse_table_alignments(cells)
                    continue
                rows_data.append(cells)
            if rows_data:
                ncols = max(len(r) for r in rows_data)
                tbl = doc.add_table(rows=len(rows_data), cols=ncols)
                tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
                set_table_borders(tbl)
                for r_idx, r_cells in enumerate(rows_data):
                    row = tbl.rows[r_idx]
                    if r_idx == 0:
                        trPr = row._tr.get_or_add_trPr()
                        trPr.append(OxmlElement("w:tblHeader"))
                    for c_idx, val in enumerate(r_cells):
                        cell = row.cells[c_idx]
                        if r_idx == 0:
                            set_cell_shading(cell, "E8EEF5")
                        elif r_idx % 2 == 0:
                            set_cell_shading(cell, "F9FAFB")
                        p = cell.paragraphs[0]
                        p.alignment = col_aligns[c_idx] if c_idx < len(col_aligns) else WD_ALIGN_PARAGRAPH.LEFT
                        p.paragraph_format.line_spacing = 1.15
                        p.paragraph_format.space_before = Pt(2)
                        p.paragraph_format.space_after = Pt(2)
                        add_formatted_runs(p, val, base_font="Arial", base_size=8.5, base_bold=(r_idx == 0))
                spacer = doc.add_paragraph()
                spacer.paragraph_format.space_after = Pt(4)
            continue

        # Headings
        if stripped.startswith("# "):
            p = doc.add_paragraph()
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT
            p.paragraph_format.space_before = Pt(0)
            p.paragraph_format.space_after = Pt(10)
            p.paragraph_format.line_spacing = 1.2
            add_formatted_runs(p, stripped[2:].strip(), base_font="Arial", base_size=15.0, base_bold=True)
            for run in p.runs:
                run.font.color.rgb = RGBColor(0x11, 0x18, 0x27)
            i += 1
            continue

        if stripped.startswith("## "):
            heading_text = stripped[3:].strip()
            in_figure_section = heading_text.lower().startswith("figure")
            if heading_text.lower().startswith("table 1") or in_figure_section:
                doc.add_page_break()
            p = doc.add_paragraph()
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT
            p.paragraph_format.space_before = Pt(8)
            p.paragraph_format.space_after = Pt(6)
            p.paragraph_format.keep_with_next = True
            display_heading = "Figures and Figure Legends" if in_figure_section else heading_text
            add_formatted_runs(p, display_heading, base_font="Arial", base_size=12.5, base_bold=True)
            for run in p.runs:
                run.font.color.rgb = RGBColor(0x00, 0x5A, 0x8D)
            i += 1
            continue

        if stripped.startswith("### "):
            p = doc.add_paragraph()
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT
            p.paragraph_format.space_before = Pt(8)
            p.paragraph_format.space_after = Pt(4)
            p.paragraph_format.keep_with_next = True
            add_formatted_runs(p, stripped[4:].strip(), base_font="Arial", base_size=11.0, base_bold=True)
            for run in p.runs:
                run.font.color.rgb = RGBColor(0x1F, 0x29, 0x37)
            i += 1
            continue

        # Embedded Figures paired with their Figure Legends
        if in_figure_section:
            matched_img: Path | None = None
            for prefix, filename in FIGURE_EMBED_MAP:
                if stripped.startswith(prefix):
                    candidate = FIGURES_DIR / filename
                    if not candidate.exists():
                        raise FileNotFoundError(f"Expected figure image not found: {candidate}")
                    matched_img = candidate
                    break
            if matched_img is not None:
                if embedded_count > 0:
                    doc.add_page_break()
                img_p = doc.add_paragraph()
                img_p.alignment = WD_ALIGN_PARAGRAPH.CENTER
                img_p.paragraph_format.space_before = Pt(4)
                img_p.paragraph_format.space_after = Pt(6)
                img_p.paragraph_format.keep_with_next = True
                draw_w = compute_fit_width_cm(matched_img, max_w_cm=15.6, max_h_cm=19.0)
                img_p.add_run().add_picture(str(matched_img), width=Cm(draw_w))
                embedded_count += 1

                # Collect legend title line + immediately following description line if present
                legend_parts = [stripped]
                if i + 1 < len(lines):
                    nxt = lines[i + 1].strip()
                    if nxt and not nxt.startswith("**") and not nxt.startswith("#") and nxt != "---":
                        legend_parts.append(nxt)
                        i += 1

                cap_p = doc.add_paragraph()
                cap_p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
                cap_p.paragraph_format.line_spacing = 1.25
                cap_p.paragraph_format.space_before = Pt(2)
                cap_p.paragraph_format.space_after = Pt(10)
                add_formatted_runs(cap_p, " ".join(legend_parts), base_font="Times New Roman", base_size=10.0)
                i += 1
                continue

        # Bulleted items
        if stripped.startswith("- "):
            p = doc.add_paragraph(style="List Bullet")
            p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
            p.paragraph_format.line_spacing = 1.35
            p.paragraph_format.space_after = Pt(3)
            add_formatted_runs(p, stripped[2:].strip(), base_font="Times New Roman", base_size=10.5)
            i += 1
            continue

        # Numbered reference lines
        ref_m = re.match(r"^(\d+)\.\s+(.*)$", stripped)
        if ref_m:
            p = doc.add_paragraph()
            p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
            p.paragraph_format.left_indent = Cm(0.75)
            p.paragraph_format.first_line_indent = Cm(-0.75)
            p.paragraph_format.line_spacing = 1.25
            p.paragraph_format.space_after = Pt(3)
            add_formatted_runs(p, f"{ref_m.group(1)}. {ref_m.group(2)}", base_font="Times New Roman", base_size=9.5)
            i += 1
            continue

        # Standard paragraph
        p = doc.add_paragraph()
        if any(stripped.startswith(pref) for pref in LEFT_ALIGN_PREFIXES):
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT
            p.paragraph_format.line_spacing = 1.25
            p.paragraph_format.space_after = Pt(3)
        else:
            p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
            p.paragraph_format.line_spacing = 1.45
            p.paragraph_format.space_after = Pt(6)
        add_formatted_runs(p, stripped, base_font="Times New Roman", base_size=11.0)
        i += 1

    doc.save(str(MANUSCRIPT_DOCX))
    print(
        f"Exported styled iMeta DOCX (A4, justified, {embedded_count} embedded figures): "
        f"{MANUSCRIPT_DOCX} ({MANUSCRIPT_DOCX.stat().st_size:,} bytes)"
    )


if __name__ == "__main__":
    build_docx()
