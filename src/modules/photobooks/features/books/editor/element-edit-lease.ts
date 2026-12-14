export type ElementLeaseAcquisition =
  | { kind: "acquired"; expiresAt: string }
  | { kind: "busy"; expiresAt: string }
  | { kind: "denied" }
  | { kind: "cancelled" };

function newLeaseToken(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

function expiry(value: unknown): string {
  if (typeof value !== "string" || !Number.isFinite(Date.parse(value))) {
    throw new Error("Invalid element lease response");
  }
  return value;
}

export class ElementEditLeaseClient {
  private readonly leaseToken = newLeaseToken();
  private readonly url: string;
  private held = false;
  private acquired = false;
  private expiresAt: string | null = null;
  private generation = 0;
  private acquiring: Promise<ElementLeaseAcquisition> | null = null;

  constructor(
    bookId: string,
    pageId: string,
    elementId: string,
    private readonly request: typeof fetch = (...args) =>
      globalThis.fetch(...args),
  ) {
    this.url = `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(elementId)}/lease`;
  }

  get heldToken(): string | null {
    return this.held ? this.leaseToken : null;
  }

  private send(method: "POST" | "PATCH" | "DELETE") {
    return this.request(this.url, {
      method,
      credentials: "same-origin",
      cache: "no-store",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ leaseToken: this.leaseToken }),
    });
  }

  async acquire(): Promise<ElementLeaseAcquisition> {
    if (this.held && this.expiresAt) {
      return { kind: "acquired", expiresAt: this.expiresAt };
    }
    if (this.acquiring) return this.acquiring;
    const generation = ++this.generation;
    const attempt = this.acquireOnce(generation);
    this.acquiring = attempt;
    try {
      return await attempt;
    } finally {
      if (this.acquiring === attempt) this.acquiring = null;
    }
  }

  private async acquireOnce(
    generation: number,
  ): Promise<ElementLeaseAcquisition> {
    const response = await this.send("POST");
    if (response.status === 401 || response.status === 403)
      return { kind: "denied" };
    if (response.status === 409) {
      const result: unknown = await response.json();
      if (
        !result ||
        typeof result !== "object" ||
        (result as { acquired?: unknown }).acquired !== false
      ) {
        throw new Error("Invalid element lease response");
      }
      return {
        kind: "busy",
        expiresAt: expiry((result as { expiresAt?: unknown }).expiresAt),
      };
    }
    if (!response.ok)
      throw new Error(`Element lease acquire failed (${response.status})`);
    const result: unknown = await response.json();
    if (
      !result ||
      typeof result !== "object" ||
      (result as { acquired?: unknown }).acquired !== true
    ) {
      throw new Error("Invalid element lease response");
    }
    const expiresAt = expiry((result as { expiresAt?: unknown }).expiresAt);
    if (generation !== this.generation) {
      await this.send("DELETE").catch(() => undefined);
      return { kind: "cancelled" };
    }
    this.held = true;
    this.acquired = true;
    this.expiresAt = expiresAt;
    return { kind: "acquired", expiresAt };
  }

  async renew(): Promise<boolean> {
    if (!this.held) return false;
    const generation = this.generation;
    try {
      const response = await this.send("PATCH");
      if (generation !== this.generation) return false;
      if (response.status === 401 || response.status === 403) {
        this.held = false;
        this.expiresAt = null;
        return false;
      }
      if (!response.ok)
        throw new Error(`Element lease renewal failed (${response.status})`);
      const result: unknown = await response.json();
      if (
        !result ||
        typeof result !== "object" ||
        typeof (result as { renewed?: unknown }).renewed !== "boolean"
      ) {
        throw new Error("Invalid element lease response");
      }
      this.held = (result as { renewed: boolean }).renewed;
      if (!this.held) this.expiresAt = null;
      return this.held;
    } catch (error) {
      this.held = false;
      this.expiresAt = null;
      throw error;
    }
  }

  async release(): Promise<boolean> {
    ++this.generation;
    const wasAcquired = this.acquired;
    this.held = false;
    this.acquired = false;
    this.expiresAt = null;
    if (!wasAcquired) return false;
    const response = await this.send("DELETE");
    if (response.status === 401 || response.status === 403) return false;
    if (!response.ok)
      throw new Error(`Element lease release failed (${response.status})`);
    const result: unknown = await response.json();
    if (
      !result ||
      typeof result !== "object" ||
      typeof (result as { released?: unknown }).released !== "boolean"
    ) {
      throw new Error("Invalid element lease response");
    }
    return (result as { released: boolean }).released;
  }
}
