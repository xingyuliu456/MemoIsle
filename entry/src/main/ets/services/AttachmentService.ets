import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo } from '@kit.CoreFileKit';
import { AppConstants } from '../common/Constants';
import { PathUtils } from '../common/PathUtils';
import { VaultManager } from './VaultManager';

export interface PickedAttachmentResult {
  relativeVaultPath: string;
  markdownSnippet: string;
}

export class AttachmentService {
  public static async pickAndSaveImage(currentNotePath: string): Promise<PickedAttachmentResult | null> {
    const picker = new photoAccessHelper.PhotoViewPicker();
    const options = new photoAccessHelper.PhotoSelectOptions();
    options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    options.maxSelectNumber = 1;

    const result = await picker.select(options);
    if (!result.photoUris || result.photoUris.length === 0) {
      return null;
    }

    const srcUri = result.photoUris[0];
    const srcFile = fileIo.openSync(srcUri, fileIo.OpenMode.READ_ONLY);
    let dataBuf: ArrayBuffer;
    try {
      const stat = fileIo.statSync(srcFile.fd);
      dataBuf = new ArrayBuffer(stat.size);
      if (stat.size > 0) {
        fileIo.readSync(srcFile.fd, dataBuf);
      }
    } finally {
      fileIo.closeSync(srcFile);
    }

    const ext = PathUtils.extension(srcUri) || '.png';
    const now = new Date();
    const pad = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
    const fileName = `img-${now.getFullYear()}${pad(now.getMonth() + 1)}${pad(now.getDate())}-${pad(
      now.getHours()
    )}${pad(now.getMinutes())}${pad(now.getSeconds())}${ext}`;

    const noteDir = PathUtils.dirname(currentNotePath);
    const relativeVaultPath = noteDir
      ? `${noteDir}/${AppConstants.DEFAULT_ATTACHMENTS_DIR}/${fileName}`
      : `${AppConstants.DEFAULT_ATTACHMENTS_DIR}/${fileName}`;

    VaultManager.getInstance().writeBinary(relativeVaultPath, dataBuf);

    return {
      relativeVaultPath,
      markdownSnippet: `![${fileName}](./${AppConstants.DEFAULT_ATTACHMENTS_DIR}/${fileName})`
    };
  }
}
