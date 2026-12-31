"use client";

import { useEffect, useState } from "react";
import {
  Welcome,
  Workspace,
} from "@/modules/account-platform/features/home/home-layout";
import HomeDashboard from "@/modules/account-platform/features/home/home-dashboard";

type SessionState = {
  session: { accountId: string } | null;
  loaded: boolean;
};

function useSession(): SessionState {
  const [session, setSession] = useState<{ accountId: string } | null>(null);
  const [loaded, setLoaded] = useState(false);
  useEffect(() => {
    let active = true;
    fetch("/api/auth/session", { cache: "no-store" })
      .then((response) => {
        if (!active) return null;
        if (!response.ok) {
          setSession(null);
          return null;
        }
        return response.json();
      })
      .then((data) => {
        if (!active) return;
        if (
          data &&
          typeof data === "object" &&
          "accountId" in data &&
          typeof (data as { accountId: unknown }).accountId === "string"
        ) {
          setSession({ accountId: (data as { accountId: string }).accountId });
        } else {
          setSession(null);
        }
      })
      .catch(() => {
        if (!active) return;
        setSession(null);
      })
      .finally(() => {
        if (active) setLoaded(true);
      });
    return () => {
      active = false;
    };
  }, []);
  return { session, loaded };
}

export default function Home() {
  const { session, loaded } = useSession();
  if (!loaded)
    return (
      <main aria-busy="true">
        <p role="status">Đang tải…</p>
      </main>
    );
  if (!session) return <Welcome />;
  return (
    <Workspace>
      <HomeDashboard accountId={session.accountId} />
    </Workspace>
  );
}
