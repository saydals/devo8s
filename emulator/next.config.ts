import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // production static export for hosting (NEXT_EXPORT=1 npx next build -> out/)
  ...(process.env.NEXT_EXPORT === "1" ? { output: "export" as const } : {}),
  cacheComponents: process.env.NEXT_EXPORT !== "1",
  partialPrefetching: process.env.NEXT_EXPORT !== "1",
  // allow the sandbox preview gateway origin to reach the dev server
  allowedDevOrigins: ["*.space-z.ai"],
};

export default nextConfig;
