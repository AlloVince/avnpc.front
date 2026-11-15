# avnpc.front

Static frontend for [avnpc.com](https://avnpc.com), built from the Next.js application in this repository and Markdown source in `avnpc.content`.

The site is exported to static files and deployed to Cloudflare Pages by GitHub Actions. Local development uses the repository root `Makefile` (`make start / stop / restart / status`) and reads the sibling `avnpc.content/source` directly; it does not start a separate content server. Build, test, and deployment commands are documented in [docs/index.md](docs/index.md).
