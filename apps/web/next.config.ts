import type { NextConfig } from 'next';

// 'standalone' is only for the Docker image (it creates symlinks, which Windows blocks without Developer Mode).
const config: NextConfig = {
  reactStrictMode: true,
  // documents are uploaded through a server action (API limit: MAX_UPLOAD_MB, default 20)
  experimental: { serverActions: { bodySizeLimit: '21mb' } },
  output: process.env.NEXT_OUTPUT === 'standalone' ? 'standalone' : undefined,
};
export default config;
