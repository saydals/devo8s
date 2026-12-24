import { NextResponse } from "next/server";
import { getEmuManager } from "@/lib/emuManager";

export const dynamic = "force-dynamic";
export const runtime = "nodejs";

export async function GET() {
  const emu = getEmuManager();
  return NextResponse.json(emu.getStatus());
}