"use client";
import { useRef, useState } from "react";
import { tripsRequest, TripApiError, newCommandId } from "../client";
import styles from "../travel.module.css";

export type DocumentInfo = {
  id: string;
  serviceId: string | null;
  name: string;
  mine: boolean;
  download: boolean;
  shared: boolean;
  version: number;
};
type Props = {
  tripId: string;
  shared: boolean;
  editable: boolean;
  documents: DocumentInfo[];
  services: { id: string; title: string }[];
  refresh: () => void;
};

export function Documents({
  tripId,
  shared,
  editable,
  documents,
  services,
  refresh,
}: Props) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const command = useRef(newCommandId());
  const endpoint = "/api/trips/documents";
  async function change(action: () => Promise<void>) {
    setBusy(true);
    setError("");
    setNotice("");
    try {
      await action();
      refresh();
    } catch (e) {
      setError(
        e instanceof TripApiError
          ? e.message
          : "Chưa lưu được tài liệu. Hãy kiểm tra kết nối rồi thử lại.",
      );
    } finally {
      setBusy(false);
    }
  }
  return (
    <section className={styles.card}>
      <h2>Tài liệu chuyến đi</h2>
      <p className={styles.muted}>
        Mỗi tệp mặc định chỉ mình bạn xem được. Chia sẻ bản xem trước vẫn cho
        phép người xem giữ một bản sao.
      </p>
      {editable && (
        <form
          onChange={() => {
            command.current = newCommandId();
            setNotice("");
          }}
          onSubmit={(event) => {
            event.preventDefault();
            const form = event.currentTarget;
            const data = new FormData(form);
            const file = data.get("file") as File;
            void change(async () => {
              const response = await fetch(endpoint, {
                method: "POST",
                headers: {
                  "X-Trip-Id": tripId,
                  "X-Service-Id": String(data.get("serviceId")),
                  "X-Command-Id": command.current,
                  "X-File-Name": encodeURIComponent(file.name),
                  "Content-Type": file.type,
                },
                body: file,
              });
              if (!response.ok) {
                if (response.status === 400 || response.status === 413)
                  throw new TripApiError(400);
                throw new TripApiError(response.status);
              }
              await response.json();
              command.current = newCommandId();
              form.reset();
              setNotice("Đã lưu tài liệu riêng tư.");
            });
          }}
        >
          <fieldset disabled={busy} className={styles.formGrid}>
            <label className={styles.field}>
              Gắn tài liệu với
              <select name="serviceId">
                <option value="">Chuyến đi</option>
                {services.map((s) => (
                  <option key={s.id} value={s.id}>
                    {s.title}
                  </option>
                ))}
              </select>
            </label>
            <label className={styles.field}>
              Tệp PDF, PNG, JPEG hoặc TXT (mặc định tối đa 5 MiB)
              <input
                required
                type="file"
                name="file"
                accept=".pdf,.png,.jpeg,.jpg,.txt"
              />
            </label>
            <button className={styles.btn} type="submit">
              Tải lên riêng tư
            </button>
          </fieldset>
        </form>
      )}
      {busy && <p role="status">Đang lưu…</p>}
      {error && (
        <p role="alert" className={styles.alert}>
          {error} Kiểm tra loại và kích thước tệp. Đặt chỗ đã lưu vẫn được giữ.
        </p>
      )}
      {notice && <p role="status">{notice}</p>}
      {documents.length === 0 && <p>Chưa có tài liệu để xem.</p>}
      {documents.map((d) => (
        <article key={d.id} className={styles.listItem}>
          <strong>{d.name}</strong> ·{" "}
          {services.find((s) => s.id === d.serviceId)?.title ?? "Chuyến đi"}
          <div className={styles.actions}>
            <a
              className={styles.btn}
              href={endpoint + "?op=preview&id=" + d.id}
              target="_blank"
              rel="noreferrer"
            >
              Xem trước
            </a>
            {(d.mine || d.download) && (
              <a
                className={styles.btn}
                href={endpoint + "?op=download&id=" + d.id}
              >
                Tải xuống
              </a>
            )}
            {d.mine && (
              <label className={styles.field}>
                Quyền của người đồng hành
                <select
                  disabled={busy}
                  value={
                    !d.shared ? "private" : d.download ? "download" : "preview"
                  }
                  onChange={(e) => {
                    const access = e.target.value;
                    if (
                      !window.confirm(
                        "Xác nhận đổi quyền tài liệu sang “" +
                          e.target.selectedOptions[0].text +
                          "”?",
                      )
                    )
                      return;
                    void change(async () => {
                      await tripsRequest(
                        {},
                        {
                          op: "document.access",
                          tripId,
                          id: d.id,
                          version: d.version,
                          access,
                          confirmed: true,
                          commandId: newCommandId(),
                        },
                      );
                      setNotice("Đã cập nhật quyền tài liệu.");
                    });
                  }}
                >
                  <option value="private">Riêng tư</option>
                  <option value="preview" disabled={!shared}>
                    Cho xem trước
                  </option>
                  <option value="download" disabled={!shared}>
                    Cho xem và tải xuống
                  </option>
                </select>
              </label>
            )}
          </div>
        </article>
      ))}
    </section>
  );
}
