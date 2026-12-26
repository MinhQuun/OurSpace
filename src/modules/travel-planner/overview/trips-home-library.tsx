"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { tripsRequest, TripApiError } from "../client";
import {
  formatTripDateLabel,
  TRIP_KIND_LABELS,
  TRIP_ROLE_LABELS,
  TRIP_STATUSES,
  TRIP_STATUS_LABELS,
  type TripCard,
} from "../model";
import { DuplicateTripDialog } from "../trip/duplicate-dialog";
import { TripEditor } from "../trip/trip-editor";
import styles from "../travel.module.css";

type HomeData = {
  nextTrip: TripCard | null;
  dreams: TripCard[];
  planning: TripCard[];
  completed: TripCard[];
};

type LibraryData = {
  count: number;
  size: number;
  trips: TripCard[];
};

function TripTile({
  trip,
  onDuplicate,
}: {
  trip: TripCard;
  onDuplicate: (trip: TripCard) => void;
}) {
  return (
    <article className={styles.card}>
      <h3>
        <Link href={`/trips/${trip.id}`}>{trip.title}</Link>
      </h3>
      <div className={styles.badgeRow}>
        <span className={styles.badge}>{TRIP_STATUS_LABELS[trip.status]}</span>
        <span className={styles.badge}>{TRIP_KIND_LABELS[trip.tripKind]}</span>
        <span className={styles.badge}>
          {trip.isShared ? "Đã chia sẻ" : "Riêng tư"}
        </span>
        <span className={styles.badge}>{TRIP_ROLE_LABELS[trip.role]}</span>
        {trip.isArchived && <span className={styles.badgeWarn}>Lưu trữ</span>}
      </div>
      <p className={styles.muted}>{formatTripDateLabel(trip)}</p>
      {trip.destinations.length > 0 && (
        <p className={styles.muted}>
          Điểm đến: {trip.destinations.map((d) => d.name).join(" → ")}
        </p>
      )}
      <div className={styles.actions}>
        <Link href={`/trips/${trip.id}`} className={styles.btn}>
          Mở chuyến đi
        </Link>
        <button
          type="button"
          className={styles.btn}
          onClick={() => onDuplicate(trip)}
        >
          Nhân bản
        </button>
      </div>
    </article>
  );
}

export function TripsHomeLibrary() {
  const router = useRouter();
  const [tab, setTab] = useState<"home" | "library" | "archived">("home");
  const [showCreate, setShowCreate] = useState(false);
  const [duplicateTarget, setDuplicateTarget] = useState<TripCard | null>(null);
  const [home, setHome] = useState<HomeData | null>(null);
  const [library, setLibrary] = useState<LibraryData | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const [text, setText] = useState("");
  const [statusFilter, setStatusFilter] = useState("");
  const [yearFilter, setYearFilter] = useState("");
  const [byFilter, setByFilter] = useState("");
  const [participant, setParticipant] = useState("");
  const [memories, setMemories] = useState(false);
  const [goal, setGoal] = useState(false);
  const [sort, setSort] = useState("updated");

  const [reloadTick, setReloadTick] = useState(0);

  const loadData = useCallback(() => {
    setReloadTick((v) => v + 1);
  }, []);

  useEffect(() => {
    let active = true;
    const query: Record<string, string> =
      tab === "home"
        ? { view: "home" }
        : {
            view: "library",
            archived: tab === "archived" ? "true" : "false",
            sort,
          };
    if (tab !== "home") {
      if (text.trim()) query.text = text.trim();
      if (statusFilter) query.status = statusFilter;
      if (yearFilter) query.year = yearFilter;
      if (participant) query.participant = participant;
      if (memories) query.memories = "true";
      if (goal) query.goal = "true";
      if (byFilter) query.by = byFilter;
    }
    Promise.resolve()
      .then(() => {
        if (!active) return null;
        setLoading(true);
        setError(null);
        return tripsRequest<HomeData | LibraryData>(query);
      })
      .then((res) => {
        if (!active || !res) return;
        if (tab === "home") {
          setHome(res as HomeData);
        } else {
          setLibrary(res as LibraryData);
        }
      })
      .catch((err) => {
        if (!active) return;
        setError(
          err instanceof TripApiError
            ? err.message
            : "Không thể tải danh sách chuyến đi.",
        );
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [
    tab,
    text,
    statusFilter,
    yearFilter,
    byFilter,
    participant,
    memories,
    goal,
    sort,
    reloadTick,
  ]);

  function handleDuplicate(trip: TripCard) {
    setError(null);
    setNotice(null);
    setDuplicateTarget(trip);
  }

  return (
    <main className={styles.shell}>
      <header className={styles.topbar}>
        <div>
          <p className={styles.muted}>OUR SPACE · TRAVEL &amp; TRIP PLANNER</p>
          <h1>Du lịch và hành trình</h1>
        </div>
        <nav className={styles.navLinks}>
          <Link href="/">Trang chủ</Link>
          <Link href="/places">Địa điểm</Link>
          <Link href="/calendar">Lịch</Link>
          <Link href="/diary">Nhật ký</Link>
          <Link href="/account/trash">Thùng rác</Link>
          <button
            type="button"
            className={`${styles.btn} ${styles.btnPrimary}`}
            onClick={() => setShowCreate((v) => !v)}
          >
            {showCreate ? "Đóng form tạo" : "Tạo chuyến đi"}
          </button>
        </nav>
      </header>

      {showCreate && (
        <TripEditor
          mode="create"
          onSaved={(tripId) => {
            setShowCreate(false);
            router.push(`/trips/${tripId}`);
          }}
          onCancel={() => setShowCreate(false)}
        />
      )}

      {duplicateTarget && (
        <DuplicateTripDialog
          tripId={duplicateTarget.id}
          tripTitle={duplicateTarget.title}
          onDuplicated={(tripId) => {
            setDuplicateTarget(null);
            setNotice(
              "Đã nhân bản chuyến đi (không sao chép chi phí/booking/tài liệu riêng).",
            );
            router.push(`/trips/${tripId}`);
          }}
          onClose={() => setDuplicateTarget(null)}
        />
      )}

      <div className={styles.tabs} role="tablist">
        <button
          type="button"
          role="tab"
          aria-selected={tab === "home"}
          className={`${styles.tabBtn} ${tab === "home" ? styles.tabBtnActive : ""}`}
          onClick={() => setTab("home")}
        >
          Trang chủ du lịch
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "library"}
          className={`${styles.tabBtn} ${tab === "library" ? styles.tabBtnActive : ""}`}
          onClick={() => setTab("library")}
        >
          Thư viện &amp; tìm kiếm
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "archived"}
          className={`${styles.tabBtn} ${tab === "archived" ? styles.tabBtnActive : ""}`}
          onClick={() => setTab("archived")}
        >
          Đã lưu trữ
        </button>
      </div>

      {error && (
        <div role="alert" className={styles.alert}>
          {error}
        </div>
      )}
      {notice && (
        <div role="status" className={styles.notice}>
          {notice}
        </div>
      )}

      {tab === "home" && (
        <>
          {loading && <p role="status">Đang tải…</p>}
          {!loading && home && (
            <>
              {home.nextTrip ? (
                <section className={styles.card}>
                  <h2>Chuyến đi sắp tới</h2>
                  <TripTile
                    trip={home.nextTrip}
                    onDuplicate={handleDuplicate}
                  />
                </section>
              ) : (
                <section className={styles.card}>
                  <h2>Chưa có chuyến đi sắp tới</h2>
                  <p className={styles.muted}>
                    Hãy tạo một Dream Trip chưa cần ngày hoặc một Quick Trip để
                    bắt đầu hành trình.
                  </p>
                </section>
              )}

              <section>
                <h2>Đang mơ ước ({home.dreams.length})</h2>
                {home.dreams.length === 0 ? (
                  <p className={styles.muted}>Chưa có chuyến đi mơ ước nào.</p>
                ) : (
                  <div className={styles.grid}>
                    {home.dreams.map((t) => (
                      <TripTile
                        key={t.id}
                        trip={t}
                        onDuplicate={handleDuplicate}
                      />
                    ))}
                  </div>
                )}
              </section>

              <section>
                <h2>Đang lên kế hoạch ({home.planning.length})</h2>
                {home.planning.length === 0 ? (
                  <p className={styles.muted}>
                    Chưa có chuyến đi đang lập lịch.
                  </p>
                ) : (
                  <div className={styles.grid}>
                    {home.planning.map((t) => (
                      <TripTile
                        key={t.id}
                        trip={t}
                        onDuplicate={handleDuplicate}
                      />
                    ))}
                  </div>
                )}
              </section>

              <section>
                <h2>Đã hoàn thành gần đây ({home.completed.length})</h2>
                {home.completed.length === 0 ? (
                  <p className={styles.muted}>Chưa có chuyến đi hoàn thành.</p>
                ) : (
                  <div className={styles.grid}>
                    {home.completed.map((t) => (
                      <TripTile
                        key={t.id}
                        trip={t}
                        onDuplicate={handleDuplicate}
                      />
                    ))}
                  </div>
                )}
              </section>
            </>
          )}
        </>
      )}

      {(tab === "library" || tab === "archived") && (
        <>
          <form
            className={styles.card}
            onSubmit={(e) => {
              e.preventDefault();
              loadData();
            }}
          >
            <div className={styles.formGrid}>
              <label className={styles.field}>
                <span>Tìm theo tên, điểm đến, mô tả</span>
                <input
                  type="search"
                  value={text}
                  onChange={(e) => setText(e.target.value)}
                  placeholder="Ví dụ: Đà Lạt, Kyoto..."
                />
              </label>
              <label className={styles.field}>
                <span>Trạng thái</span>
                <select
                  value={statusFilter}
                  onChange={(e) => setStatusFilter(e.target.value)}
                >
                  <option value="">Tất cả</option>
                  <option value="upcoming">Sắp tới (có ngày xác nhận)</option>
                  {TRIP_STATUSES.map((s) => (
                    <option key={s} value={s}>
                      {TRIP_STATUS_LABELS[s]}
                    </option>
                  ))}
                </select>
              </label>
              <label className={styles.field}>
                <span>Năm</span>
                <input
                  type="number"
                  min="1900"
                  max="2100"
                  value={yearFilter}
                  onChange={(e) => setYearFilter(e.target.value)}
                  placeholder="2027"
                />
              </label>
              <label className={styles.field}>
                <span>Người tạo</span>
                <select
                  value={byFilter}
                  onChange={(e) => setByFilter(e.target.value)}
                >
                  <option value="">Tất cả được phép xem</option>
                  <option value="me">Của tôi</option>
                  <option value="other">Người đồng hành</option>
                </select>
              </label>
              <label className={styles.field}>
                <span>Người tham gia</span>
                <select
                  value={participant}
                  onChange={(e) => setParticipant(e.target.value)}
                >
                  <option value="">Tất cả</option>
                  <option value="both">Cả hai</option>
                  <option value="solo">Chủ sở hữu</option>
                </select>
              </label>
              <label className={styles.field}>
                <span>Sắp xếp</span>
                <select value={sort} onChange={(e) => setSort(e.target.value)}>
                  <option value="updated">Cập nhật gần nhất</option>
                  <option value="start">Ngày bắt đầu</option>
                  <option value="created">Mới tạo</option>
                  <option value="title">Tên A–Z</option>
                </select>
              </label>
              <label>
                <input
                  type="checkbox"
                  checked={memories}
                  onChange={(e) => setMemories(e.target.checked)}
                />{" "}
                Có kỷ niệm
              </label>
              <label>
                <input
                  type="checkbox"
                  checked={goal}
                  onChange={(e) => setGoal(e.target.checked)}
                />{" "}
                Có mục tiêu liên kết
              </label>
            </div>
            <div className={styles.actions}>
              <button
                type="submit"
                className={`${styles.btn} ${styles.btnPrimary}`}
              >
                Lọc
              </button>
              <button
                type="button"
                className={styles.btn}
                onClick={() => {
                  setText("");
                  setStatusFilter("");
                  setYearFilter("");
                  setByFilter("");
                  setParticipant("");
                  setGoal(false);
                  setMemories(false);
                  setSort("updated");
                }}
              >
                Xóa bộ lọc
              </button>
            </div>
          </form>

          {loading && <p role="status">Đang tải…</p>}
          {!loading && library && (
            <>
              <p className={styles.muted}>
                Tìm thấy {library.count} chuyến đi.
              </p>
              {library.trips.length === 0 ? (
                <p className={styles.muted}>Không có chuyến đi phù hợp.</p>
              ) : (
                <div className={styles.grid}>
                  {library.trips.map((t) => (
                    <TripTile
                      key={t.id}
                      trip={t}
                      onDuplicate={handleDuplicate}
                    />
                  ))}
                </div>
              )}
            </>
          )}
        </>
      )}
    </main>
  );
}
