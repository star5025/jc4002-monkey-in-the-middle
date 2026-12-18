from pptx import Presentation
from pptx.util import Emu

path = "/Users/wangzida/Desktop/副本InClassReport.pptx"
prs = Presentation(path)
print("slide size:", prs.slide_width, prs.slide_height,
      f"({prs.slide_width/914400:.2f} x {prs.slide_height/914400:.2f} in)")
print("slides:", len(prs.slides))
for i, slide in enumerate(prs.slides, 1):
    print(f"\n{'='*70}\n[Slide {i}] layout={slide.slide_layout.name}")
    for shape in slide.shapes:
        t = shape.shape_type
        name = shape.name
        txt = ""
        if shape.has_text_frame:
            txt = " | ".join(p.text for p in shape.text_frame.paragraphs if p.text.strip())
        elif shape.has_table:
            tbl = shape.table
            rows = []
            for r in tbl.rows:
                rows.append(" / ".join(c.text.replace("\n", " ") for c in r.cells))
            txt = "TABLE: " + " || ".join(rows)
        if txt.strip():
            print(f"  - {name} ({t}): {txt}")
    if slide.has_notes_slide:
        notes = slide.notes_slide.notes_text_frame.text.strip()
        if notes:
            print(f"  [NOTES]: {notes}")
