import { NextResponse } from "next/server";
import { getEmuManager, DevoButton } from "@/lib/emuManager";

export const dynamic = "force-dynamic";
export const runtime = "nodejs";

type InputBody =
  | { type: "button"; button: DevoButton; pressed: boolean }
  | { type: "touch"; down: boolean; x: number; y: number };

export async function POST(request: Request) {
  try {
    const body = (await request.json()) as InputBody;
    const emu = getEmuManager();

    if (body.type === "button") {
      emu.sendButton(body.button, Boolean(body.pressed));
      return NextResponse.json({ ok: true });
    }

    if (body.type === "touch") {
      emu.sendTouch(Boolean(body.down), Number(body.x), Number(body.y));
      return NextResponse.json({ ok: true });
    }

    return NextResponse.json({ ok: false, error: "Invalid input type" }, { status: 400 });
  } catch (err) {
    return NextResponse.json(
      { ok: false, error: err instanceof Error ? err.message : "Bad request" },
      { status: 400 }
    );
  }
}
