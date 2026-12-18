import fs from "fs";
import path from "path";

export const dynamic = "force-dynamic";
export const runtime = "nodejs";

export async function GET(request: Request) {
  const { searchParams } = new URL(request.url);
  const view = searchParams.get("view");
  const filename =
    view === "zoom" ? "devoschematic_panel.png" : "devoschematic.png";
  const filePath = path.join(process.cwd(), filename);
  const data = fs.readFileSync(filePath);
  return new Response(data, {
    headers: {
      "Content-Type": "image/png",
      "Cache-Control": "public, max-age=31536000, immutable",
    },
  });
}
