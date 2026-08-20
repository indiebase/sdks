import type { RuntimeTransport } from "./transport";

export interface StorageObject {
  id: string;
  filename: string;
  contentType: string;
  size: number;
  createdAt: number;
}

export class StorageApi {
  constructor(private readonly transport: RuntimeTransport) {}

  async list(): Promise<StorageObject[]> {
    const result = await this.transport.json<{ files: StorageObject[] }>("/v1/files");
    return result.files;
  }

  async upload(filename: string, body: BodyInit, contentType = "application/octet-stream"): Promise<StorageObject> {
    const response = await this.transport.request("/v1/files", {
      method: "POST",
      headers: {
        "Content-Type": contentType,
        "X-Indiebase-Filename": `UTF-8''${encodeURIComponent(filename)}`,
      },
      body,
    });
    const result = await this.transport.parseJson<{ file: StorageObject }>(response);
    return result.file;
  }

  download(fileId: string): Promise<Response> {
    return this.transport.request(`/v1/files/${encodeURIComponent(fileId)}`);
  }

  async delete(fileId: string): Promise<void> {
    await this.transport.request(`/v1/files/${encodeURIComponent(fileId)}`, { method: "DELETE" });
  }
}
