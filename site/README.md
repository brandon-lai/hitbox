# Hitbox site

The website for [Hitbox](../README.md): home with the live demo, how it works, benchmark, privacy and download.
Next.js 16 (app router), shadcn/ui on Base UI, Tailwind 4. The design system is in [../DESIGN.md](../DESIGN.md).

```bash
npm install
npm run dev          # http://localhost:3000
npm test             # the browser decoder must match the Swift one (tests/parity.json)
npm run build
```

`public/model.bin` and `tests/parity.json` come from `engine/.build/release/hitbox-cli export-web --out site/public/model.bin --fixtures site/tests/parity.json`.
`data/results.json` is a copy of `bench/results.json`.
