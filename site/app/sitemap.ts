import type { MetadataRoute } from "next"
import { SITE } from "@/lib/site"

export default function sitemap(): MetadataRoute.Sitemap {
  return ["", "/test", "/how-it-works", "/benchmark", "/privacy", "/download"].map((path) => ({
    url: `${SITE.url}${path}`,
  }))
}
