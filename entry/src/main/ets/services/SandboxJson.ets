import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

// A failed write must leave the previous registry / sync baseline intact.
export function writeJson(path: string, value: Object): void {
  const tmp = path + '.tmp';
  const bytes = new util.TextEncoder().encodeInto(JSON.stringify(value));
  const file = fileIo.openSync(tmp, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
  try {
    const written = fileIo.writeSync(file.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
    if (written !== bytes.byteLength) {
      throw new Error('存储空间不足，无法保存配置');
    }
    fileIo.fsyncSync(file.fd);
  } finally {
    fileIo.closeSync(file);
  }
  fileIo.renameSync(tmp, path);
}
