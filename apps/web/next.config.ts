import type { NextConfig } from 'next';

// 'standalone' is only for the Docker image (it creates symlinks, which Windows blocks without Developer Mode).
const config: NextConfig = {
  reactStrictMode: true,
  output: process.env.NEXT_OUTPUT === 'standalone' ? 'standalone' : undefined,
};
export default config;
