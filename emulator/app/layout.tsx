import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Walkera Devo 8S — DeviationTX Firmware Emulator",
  description: "Real DeviationTX Devo 8S firmware emulator with LCD touchscreen and 6 navigation buttons",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="ko">
      <body>{children}</body>
    </html>
  );
}
