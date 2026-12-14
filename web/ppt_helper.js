// web/ppt_helper.js

function loadPptxGen() {
  return new Promise((resolve, reject) => {
    if (window.PptxGenJS) {
      resolve(window.PptxGenJS);
      return;
    }
    const savedDefine = window.define;
    window.define = undefined;

    const script = document.createElement("script");
    script.src = "https://cdn.jsdelivr.net/npm/pptxgenjs@3.12.0/dist/pptxgen.bundle.js";
    script.onload = () => {
      window.define = savedDefine;
      resolve(window.PptxGenJS);
    };
    script.onerror = (err) => {
      window.define = savedDefine;
      reject(err);
    };
    document.head.appendChild(script);
  });
}

async function generatePPTX(title, filename, content) {
  try {
    await loadPptxGen();
    let pptx = new PptxGenJS();
    pptx.layout = "LAYOUT_WIDE";
    pptx.author = "StudyVille AI";
    pptx.title = title || "AI Presentation";

    const slides = (content || "").split(/SLIDE\s+\d+[:\-]/gi).filter(Boolean) || [];

    slides.forEach((slideContent, index) => {
      let slide = pptx.addSlide();
      slide.background = { color: "FFFFFF" };

      let titleMatch = slideContent.match(/Title:\s*(.*)/i);
      let contentMatch = slideContent.match(/Content:\s*([\s\S]*)/i);

      let slideTitle = titleMatch ? titleMatch[1].trim() : `Slide ${index + 1}`;
      let slideText = contentMatch ? contentMatch[1].trim() : slideContent;

      // Header Graphic (StudyVille Deep Navy & Gold)
      slide.addShape(pptx.ShapeType.rect, { x: 0, y: 0, w: 13.33, h: 0.7, fill: { color: "00386A" } });
      slide.addText(title || "AI Presentation", { x: 0.4, y: 0.18, w: 8, h: 0.3, fontSize: 18, bold: true, color: "FFFFFF" });
      slide.addText(`${index + 1}`, { x: 12.3, y: 0.18, w: 0.5, h: 0.3, align: "right", fontSize: 14, bold: true, color: "E6A827" });

      // Slide Title
      slide.addText(slideTitle, { x: 0.7, y: 1, w: 11, h: 0.8, fontSize: 26, bold: true, color: "00386A" });

      // Content Box (Soft Cream with Gold border)
      slide.addShape(pptx.ShapeType.roundRect, {
        x: 0.7,
        y: 2,
        w: 11.5,
        h: 3.2,
        fill: { color: "FFF8EB" },
        line: { color: "F3C972", pt: 1 },
        radius: 0.15,
      });
      slide.addText(slideText, { x: 1, y: 2.3, w: 10.8, h: 2.5, fontSize: 18, color: "1E293B", breakLine: true, valign: "mid" });

      // Footer
      slide.addShape(pptx.ShapeType.line, { x: 0.5, y: 6.8, w: 12, h: 0, line: { color: "E5E7EB", pt: 1 } });
      slide.addText("StudyVille AI • Generated Presentation", { x: 0.6, y: 6.9, w: 6, h: 0.2, fontSize: 10, color: "999999" });
    });

    pptx.writeFile({ fileName: filename || "AI-Presentation.pptx" });
  } catch (e) {
    console.error("Failed to generate PPTX:", e);
  }
}