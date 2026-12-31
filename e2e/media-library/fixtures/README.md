[OurSpace](../../../README.md) / [Playwright tests](../../README.md) / M02 fixture

# HEIC decoder fixture

[`heic-cc0-chart.heic`](heic-cc0-chart.heic) is a synthetic CC0 color chart
published as `heic-with-jpg-extension.jpg` at <https://heic.fyi/heic-sample-files>.
The original bytes are HEIC, and the generated chart contains no personal data.

**SHA-256**

```text
4d9de558632740b6ba93b5d8624f0c4cf08a541276b310bbb4c28c67d9a49443
```

## Tests that use the fixture

| Coverage | What it checks |
| --- | --- |
| [Image validation](../../../src/modules/media-library/media/images/validate-image.test.ts) and [rendition generation](../../../src/modules/media-library/media/images/image-variant.test.ts) | Decoding from the original bytes |
| [Media upload HTTP](../api/media.spec.ts) | Private storage of the original and delivery of decoded previews and variants |
| [Album library](../albums/library.spec.ts) | HEIC file selection, original upload, and the gallery preview |

See the [M02 test commands](../../../src/modules/media-library/README.md#kiểm-tra-upload-và-heic)
to run the unit or Playwright coverage.
