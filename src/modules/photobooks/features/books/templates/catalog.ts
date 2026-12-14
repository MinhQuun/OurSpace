export type TemplateOrientation = "portrait" | "landscape" | "either";

export type TemplateLayout = {
  x: number;
  y: number;
  width: number;
  height: number;
};

export type PhotobookTemplateElement = {
  type: "text" | "shape";
  role: "canvas";
  text?: string;
  shape?: "rectangle" | "ellipse";
  fillColor?: string;
  borderColor?: string;
  borderWidth?: number;
  opacity?: number;
  layout: TemplateLayout;
  typography?: {
    fontFamily: "Arial" | "Georgia" | "Trebuchet MS";
    fontSize: number;
    color: string;
    textAlign: "left" | "center" | "right";
  };
};

export type PhotobookTemplate = {
  id: string;
  name: string;
  orientation: TemplateOrientation;
  styleGroup: string;
  description: string;
  slots: number;
  elements: readonly PhotobookTemplateElement[];
};

const text = (
  value: string,
  x: number,
  y: number,
  width: number,
  height: number,
  options: Partial<NonNullable<PhotobookTemplateElement["typography"]>> = {},
): PhotobookTemplateElement => ({
  type: "text",
  role: "canvas",
  text: value,
  layout: { x, y, width, height },
  typography: {
    fontFamily: options.fontFamily ?? "Arial",
    fontSize: options.fontSize ?? 18,
    color: options.color ?? "#292520",
    textAlign: options.textAlign ?? "left",
  },
});

const photoSlot = (
  x: number,
  y: number,
  width: number,
  height: number,
  fillColor = "#E9E3D9",
): PhotobookTemplateElement => ({
  type: "shape",
  role: "canvas",
  shape: "rectangle",
  fillColor,
  borderColor: "#C8BFB2",
  borderWidth: 1,
  opacity: 1,
  layout: { x, y, width, height },
});

const templates: readonly PhotobookTemplate[] = [
  {
    id: "blank-canvas",
    name: "Blank Canvas",
    orientation: "either",
    styleGroup: "Tối giản",
    description: "Trang trắng để tự do sắp xếp ảnh và nội dung.",
    slots: 0,
    elements: [],
  },
  {
    id: "one-hero-photo",
    name: "One Hero Photo",
    orientation: "portrait",
    styleGroup: "Ảnh nổi bật",
    description: "Một khung ảnh lớn với tiêu đề và chú thích.",
    slots: 1,
    elements: [
      photoSlot(0.08, 0.08, 0.84, 0.66),
      text("Một khoảnh khắc đáng nhớ", 0.1, 0.79, 0.8, 0.08, {
        fontFamily: "Georgia",
        fontSize: 25,
        textAlign: "center",
      }),
      text("Thêm chú thích của bạn", 0.16, 0.89, 0.68, 0.05, {
        fontSize: 13,
        color: "#6D655C",
        textAlign: "center",
      }),
    ],
  },
  {
    id: "two-polaroids",
    name: "Two Polaroids",
    orientation: "portrait",
    styleGroup: "Ảnh ghép",
    description: "Hai khung ảnh lệch nhẹ cùng dòng ghi chú ngắn.",
    slots: 2,
    elements: [
      photoSlot(0.08, 0.16, 0.39, 0.45, "#F0EBE2"),
      photoSlot(0.53, 0.1, 0.39, 0.45, "#F0EBE2"),
      text("Hai điều muốn nhớ", 0.12, 0.7, 0.76, 0.09, {
        fontFamily: "Georgia",
        fontSize: 24,
        textAlign: "center",
      }),
      text("Một câu chuyện của chúng mình", 0.12, 0.82, 0.76, 0.06, {
        fontSize: 14,
        color: "#6D655C",
        textAlign: "center",
      }),
    ],
  },
  {
    id: "memory-collage",
    name: "Memory Collage",
    orientation: "portrait",
    styleGroup: "Ảnh ghép",
    description: "Bố cục ghép ba ảnh với tiêu đề ở chân trang.",
    slots: 3,
    elements: [
      photoSlot(0.08, 0.09, 0.52, 0.4),
      photoSlot(0.64, 0.09, 0.28, 0.27, "#ECE2D9"),
      photoSlot(0.64, 0.4, 0.28, 0.3, "#E5E8E1"),
      text("Những ngày bình yên", 0.1, 0.79, 0.8, 0.1, {
        fontFamily: "Georgia",
        fontSize: 24,
        textAlign: "center",
      }),
    ],
  },
  {
    id: "diary-photo",
    name: "Diary & Photo",
    orientation: "portrait",
    styleGroup: "Nhật ký",
    description: "Ảnh đi cùng vùng nội dung nhật ký nhiều dòng.",
    slots: 1,
    elements: [
      text("Ngày đặc biệt", 0.1, 0.08, 0.8, 0.08, {
        fontFamily: "Georgia",
        fontSize: 24,
      }),
      photoSlot(0.1, 0.2, 0.8, 0.42),
      text(
        "Viết lại điều mình muốn nhớ về ngày hôm nay…",
        0.1,
        0.68,
        0.8,
        0.22,
        {
          fontFamily: "Georgia",
          fontSize: 16,
          color: "#514A42",
        },
      ),
    ],
  },
  {
    id: "minimal-magazine",
    name: "Minimal Magazine",
    orientation: "landscape",
    styleGroup: "Tạp chí",
    description: "Ảnh lớn bên trái, tiêu đề và ghi chú bên phải.",
    slots: 1,
    elements: [
      photoSlot(0.06, 0.09, 0.55, 0.82),
      text("A day\ntogether", 0.68, 0.2, 0.27, 0.28, {
        fontFamily: "Georgia",
        fontSize: 28,
      }),
      text(
        "Một câu chuyện nhỏ về chuyến đi của chúng mình.",
        0.68,
        0.57,
        0.25,
        0.2,
        {
          fontSize: 14,
          color: "#6D655C",
        },
      ),
    ],
  },
  {
    id: "travel-memory",
    name: "Travel Memory",
    orientation: "landscape",
    styleGroup: "Du lịch",
    description: "Khung ảnh chuyến đi với địa điểm và ghi chú.",
    slots: 1,
    elements: [
      photoSlot(0.06, 0.08, 0.58, 0.84, "#DCE5E1"),
      text("CHUYẾN ĐI", 0.7, 0.17, 0.24, 0.06, {
        fontSize: 12,
        color: "#7A6B53",
      }),
      text("Đà Lạt", 0.7, 0.29, 0.24, 0.12, {
        fontFamily: "Georgia",
        fontSize: 26,
      }),
      text("Địa điểm và ghi chú của hai bạn", 0.7, 0.49, 0.24, 0.18, {
        fontSize: 14,
        color: "#6D655C",
      }),
    ],
  },
  {
    id: "letter-to-you",
    name: "Letter to You",
    orientation: "portrait",
    styleGroup: "Thư tay",
    description: "Trang thư với lời nhắn và một khung ảnh nhỏ.",
    slots: 1,
    elements: [
      text("Gửi người mình thương,", 0.1, 0.12, 0.8, 0.1, {
        fontFamily: "Georgia",
        fontSize: 24,
      }),
      text(
        "Có những điều giản dị khiến mỗi ngày trở nên đặc biệt…",
        0.1,
        0.28,
        0.8,
        0.27,
        {
          fontFamily: "Georgia",
          fontSize: 17,
          color: "#514A42",
        },
      ),
      photoSlot(0.58, 0.66, 0.32, 0.22, "#F0E8DE"),
      text("Luôn ở bên nhau", 0.1, 0.78, 0.4, 0.07, {
        fontFamily: "Georgia",
        fontSize: 16,
        color: "#7A514C",
      }),
    ],
  },
  {
    id: "four-photo-grid",
    name: "Four-Photo Grid",
    orientation: "landscape",
    styleGroup: "Lưới ảnh",
    description: "Bốn khung ảnh cân đối cùng tiêu đề ngắn.",
    slots: 4,
    elements: [
      photoSlot(0.08, 0.1, 0.38, 0.34),
      photoSlot(0.54, 0.1, 0.38, 0.34, "#E8E2D8"),
      photoSlot(0.08, 0.5, 0.38, 0.34, "#E5E8E1"),
      photoSlot(0.54, 0.5, 0.38, 0.34, "#ECE2D9"),
      text("Bốn khoảnh khắc", 0.24, 0.86, 0.52, 0.07, {
        fontFamily: "Georgia",
        fontSize: 18,
        textAlign: "center",
      }),
    ],
  },
  {
    id: "celebration",
    name: "Celebration",
    orientation: "portrait",
    styleGroup: "Kỷ niệm",
    description: "Một khung ảnh lớn và lời chúc cho cột mốc.",
    slots: 1,
    elements: [
      text("HÔM NAY MÌNH KỶ NIỆM", 0.1, 0.08, 0.8, 0.08, {
        fontSize: 13,
        color: "#8A5C44",
        textAlign: "center",
      }),
      photoSlot(0.12, 0.22, 0.76, 0.52, "#F0E3DD"),
      text("Thêm tên cột mốc của hai bạn", 0.12, 0.8, 0.76, 0.1, {
        fontFamily: "Georgia",
        fontSize: 22,
        textAlign: "center",
      }),
    ],
  },
];

export function getPhotobookTemplates(): readonly PhotobookTemplate[] {
  return templates;
}

export function getPhotobookTemplate(
  templateId: string,
): PhotobookTemplate | undefined {
  return templates.find((template) => template.id === templateId);
}

export function templateFitsOrientation(
  template: PhotobookTemplate,
  orientation: "portrait" | "landscape",
): boolean {
  return (
    template.orientation === "either" || template.orientation === orientation
  );
}
