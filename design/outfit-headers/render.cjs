// From the repo root, run once to install the renderer locally.
// npm install --prefix build/art --no-save @resvg/resvg-js@2.6.2
// node design/outfit-headers/render.cjs
const { readFileSync, writeFileSync } = require('node:fs')
const { join } = require('node:path')
const { Resvg } = require('../../build/art/node_modules/@resvg/resvg-js')

const catalog = join(__dirname, '../../App/iOS/Assets.xcassets/Outfits')
// The 390 × 125 viewBox stays fixed. A 460pt header can stretch a raindrop 1.22× during a shower.
const width = 624

for (const outfit of ['duck', 'cloud', 'berry', 'tulip']) {
  const source = readFileSync(join(__dirname, outfit + '.svg'))
  const folder = join(catalog, 'outfit-' + outfit + '-header.imageset')
  const { images } = JSON.parse(readFileSync(join(folder, 'Contents.json')))
  for (const { filename, scale } of images) {
    const pixels = width * parseInt(scale, 10)
    const image = new Resvg(source, { fitTo: { mode: 'width', value: pixels } }).render()
    writeFileSync(join(folder, filename), image.asPng())
  }
}
