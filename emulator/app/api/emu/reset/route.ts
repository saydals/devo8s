import { NextResponse } from "next/server";
import { getEmuManager } from "@/lib/emuManager";

export const dynamic = "force-dynamic";
export const runtime = "nodejs";

export async function POST(request: Request) {
  try {
    let resetStorage = false;
    try {
      const body = (await request.json()) as { resetStorage?: boolean };
      resetStorage = Boolean(body?.resetStorage);
    } catch {
      // Optional JSON body
    }

    const emu = getEmuManager();
    emu.restart(resetStorage);
    return NextResponse.json({ ok: true, resetStorage });
  } catch (err) {
    return NextResponse.json(
      { ok: false, error: err instanceof Error ? err.message : "Reset failed" },
      { status: 500 }
    );
  }
}
