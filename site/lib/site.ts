export const SITE = {
  url: process.env.NEXT_PUBLIC_SITE_URL ?? "https://hitboxmac.vercel.app",
  repo: "https://github.com/brandon-lai/hitbox",
  version: "0.1.0",
  get download() {
    return `${this.repo}/releases/download/v${this.version}/Hitbox-${this.version}-universal.zip`
  },
}
