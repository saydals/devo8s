import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Devo8 Transmitter Emulator · Deviation + 4in1 + CRSF",
  description:
    "Walkera Devo8 transmitter emulator running the Deviation firmware UI with a 4-in-1 multi-module and a CRSF/ELRS module on UART1 (saydals/devo8s reference).",
};

export default function RootLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
