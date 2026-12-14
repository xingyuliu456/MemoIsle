import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';

export class PdfExportService {
  private static extractArrayBuffer(pdfData: webview.PdfData): ArrayBuffer {
    const raw: Uint8Array = pdfData.pdfArrayBuffer();
    if (!raw || raw.byteLength === 0) {
      throw new Error('生成的 PDF 数据为空，请等待页面加载完成后重试');
    }
    // Extract exact ArrayBuffer slice (fileIo.writeSync requires ArrayBuffer, not Uint8Array)
    return raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.byteLength);
  }

  public static generatePdfBuffer(controller: webview.WebviewController): Promise<ArrayBuffer> {
    const config: webview.PdfConfiguration = {
      width: 8.27,
      height: 11.69,
      marginTop: 0.45,
      marginBottom: 0.45,
      marginLeft: 0.45,
      marginRight: 0.45,
      scale: 1.0,
      shouldPrintBackground: true
    };
    return new Promise<ArrayBuffer>((resolve, reject) => {
      try {
        controller.createPdf(config, (error: BusinessError, result: webview.PdfData) => {
          if (error) {
            reject(new Error(`PDF 渲染失败 (${error.code}): ${error.message}`));
            return;
          }
          try {
            resolve(PdfExportService.extractArrayBuffer(result));
          } catch (extractErr) {
            reject(extractErr instanceof Error ? extractErr : new Error(String(extractErr)));
          }
        });
      } catch (syncErr) {
        const e = syncErr as BusinessError;
        reject(new Error(`调用 createPdf 失败 (${e.code}): ${e.message}`));
      }
    });
  }

  public static async savePdfToUserFiles(
    context: common.UIAbilityContext,
    pdfBuffer: ArrayBuffer,
    suggestedName: string
  ): Promise<boolean> {
    const docPicker = new picker.DocumentViewPicker(context);
    const saveOpts = new picker.DocumentSaveOptions();
    const safeName = suggestedName.endsWith('.pdf') ? suggestedName : `${suggestedName}.pdf`;
    saveOpts.newFileNames = [safeName];
    saveOpts.fileSuffixChoices = ['.pdf'];

    const uris = await docPicker.save(saveOpts);
    if (!uris || uris.length === 0) {
      return false;
    }

    const file = fileIo.openSync(uris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(file.fd, pdfBuffer);
    } finally {
      fileIo.closeSync(file);
    }
    return true;
  }

  public static async sharePdf(
    context: common.UIAbilityContext,
    pdfBuffer: ArrayBuffer,
    suggestedName: string
  ): Promise<void> {
    const safeName = suggestedName.endsWith('.pdf') ? suggestedName : `${suggestedName}.pdf`;
    const tempPath = `${context.cacheDir}/${safeName}`;
    const file = fileIo.openSync(
      tempPath,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
    );
    try {
      fileIo.writeSync(file.fd, pdfBuffer);
    } finally {
      fileIo.closeSync(file);
    }

    const sharedData = new systemShare.SharedData({
      utd: utd.UniformDataType.PDF,
      uri: fileUri.getUriFromPath(tempPath),
      title: safeName
    });
    const shareController = new systemShare.ShareController(sharedData);
    await shareController.show(context, {
      selectionMode: systemShare.SelectionMode.SINGLE,
      previewMode: systemShare.SharePreviewMode.DETAIL
    });
  }
}
