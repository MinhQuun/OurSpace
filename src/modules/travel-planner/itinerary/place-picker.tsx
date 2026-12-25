"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { tripsRequest, TripApiError } from "../client";
import type { PlaceOption } from "./model";
import styles from "../travel.module.css";

type Props = {
  tripShared: boolean;
  selectedId: string | null;
  onSelect: (place: PlaceOption | null, confirmPrivate: boolean) => void;
};

export function PlacePicker({ tripShared, selectedId, onSelect }: Props) {
  const [query, setQuery] = useState("");
  const [places, setPlaces] = useState<PlaceOption[]>([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [pendingPrivate, setPendingPrivate] = useState<PlaceOption | null>(
    null,
  );

  useEffect(() => {
    let active = true;
    const handle = setTimeout(() => {
      setLoading(true);
      setError(null);
      tripsRequest<{ places: PlaceOption[] }>({
        view: "place_options",
        text: query.trim(),
      })
        .then((res) => {
          if (active) setPlaces(res.places);
        })
        .catch((err) => {
          if (active) {
            setError(
              err instanceof TripApiError
                ? err.message
                : "Không tải được danh sách địa điểm M03.",
            );
          }
        })
        .finally(() => {
          if (active) setLoading(false);
        });
    }, 150);
    return () => {
      active = false;
      clearTimeout(handle);
    };
  }, [query]);

  return (
    <div className={styles.card}>
      <h3>Chọn địa điểm từ M03 (không tạo Place trùng)</h3>
      <div className={styles.formGrid}>
        <label className={styles.field}>
          <span>Tìm Place M03</span>
          <input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Quán cafe, bảo tàng, công viên..."
          />
        </label>
        <div className={styles.actions}>
          <Link href="/places" target="_blank" className={styles.btn}>
            Tạo Place mới ở M03
          </Link>
          {selectedId && (
            <button
              type="button"
              className={styles.btn}
              onClick={() => {
                setPendingPrivate(null);
                onSelect(null, false);
              }}
            >
              Gỡ liên kết Place
            </button>
          )}
        </div>
      </div>

      {error && (
        <div role="alert" className={styles.alert}>
          {error}
        </div>
      )}
      {loading && <p className={styles.muted}>Đang tìm địa điểm…</p>}

      {pendingPrivate && (
        <div className={styles.alert}>
          <p>
            <strong>{pendingPrivate.name}</strong> hiện đang ở chế độ Riêng tư
            trong M03, nhưng Trip đang được chia sẻ. Người đồng hành sẽ chỉ thấy
            “Địa điểm không khả dụng” cho tới khi bạn chia sẻ Place này ở M03.
          </p>
          <div className={styles.actions}>
            <button
              type="button"
              className={`${styles.btn} ${styles.btnPrimary}`}
              onClick={() => {
                onSelect(pendingPrivate, true);
                setPendingPrivate(null);
              }}
            >
              Xác nhận gắn Place Riêng tư
            </button>
            <button
              type="button"
              className={styles.btn}
              onClick={() => setPendingPrivate(null)}
            >
              Hủy
            </button>
          </div>
        </div>
      )}

      {!loading && places.length === 0 && (
        <p className={styles.muted}>Không có địa điểm M03 phù hợp quyền xem.</p>
      )}

      {places.length > 0 && (
        <div>
          {places.map((p) => (
            <div key={p.id} className={styles.listItem}>
              <div className={styles.actions}>
                <strong>{p.name}</strong>
                <span className={styles.badge}>
                  {p.isShared ? "Đã chia sẻ" : "Riêng tư"}
                </span>
                {p.area && <span className={styles.muted}>{p.area}</span>}
                <button
                  type="button"
                  className={`${styles.btn} ${selectedId === p.id ? styles.btnPrimary : ""}`}
                  onClick={() => {
                    if (tripShared && !p.isShared) {
                      setPendingPrivate(p);
                    } else {
                      onSelect(p, false);
                    }
                  }}
                >
                  {selectedId === p.id ? "Đã chọn" : "Chọn"}
                </button>
              </div>
              {p.address && <p className={styles.muted}>{p.address}</p>}
            </div>
          ))}
        </div>
      )}
    </div>
  );
}
