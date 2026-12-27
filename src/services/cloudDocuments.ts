import { createStore } from "solid-js/store";
import { invoke } from "@tauri-apps/api/core";

export interface StagedDocument {
  doc_id: string;
  local_path: string;
  display_name: string;
  bookmark_base64: string;
}

export interface RecentCloudFile {
  displayName: string;
  bookmarkBase64: string;
  lastOpenedAt: number;
}

const RECENT_STORAGE_KEY = "openpdfstudio.ipad.recentCloudFiles";

function loadRecentFiles(): RecentCloudFile[] {
  try {
    const raw = localStorage.getItem(RECENT_STORAGE_KEY);
    return raw ? (JSON.parse(raw) as RecentCloudFile[]) : [];
  } catch {
    return [];
  }
}

function persistRecentFiles(files: RecentCloudFile[]) {
  localStorage.setItem(RECENT_STORAGE_KEY, JSON.stringify(files.slice(0, 15)));
}

export const [cloudDocStore, setCloudDocStore] = createStore<{
  tabs: StagedDocument[];
  activeDocId: string | null;
  recentFiles: RecentCloudFile[];
  isSyncing: boolean;
}>({
  tabs: [],
  activeDocId: null,
  recentFiles: loadRecentFiles(),
  isSyncing: false,
});

function upsertRecentFile(displayName: string, bookmarkBase64: string) {
  const filtered = cloudDocStore.recentFiles.filter(
    (f) => f.bookmarkBase64 !== bookmarkBase64 && f.displayName !== displayName
  );
  const updated: RecentCloudFile[] = [
    { displayName, bookmarkBase64, lastOpenedAt: Date.now() },
    ...filtered,
  ];
  setCloudDocStore("recentFiles", updated);
  persistRecentFiles(updated);
}

// 1. Open from Google Drive / OneDrive / iCloud Picker
export async function openCloudDocument(): Promise<StagedDocument> {
  setCloudDocStore("isSyncing", true);
  try {
    const doc = await invoke<StagedDocument>("open_cloud_pdf");
    setCloudDocStore("tabs", (prev) => [...prev, doc]);
    setCloudDocStore("activeDocId", doc.doc_id);
    upsertRecentFile(doc.display_name, doc.bookmark_base64);
    return doc;
  } finally {
    setCloudDocStore("isSyncing", false);
  }
}

// 2. Re-open from Recent Files via Security-Scoped Bookmark
export async function openRecentCloudDocument(recent: RecentCloudFile): Promise<StagedDocument> {
  setCloudDocStore("isSyncing", true);
  try {
    const doc = await invoke<StagedDocument>("open_recent_cloud_pdf", {
      bookmarkBase64: recent.bookmarkBase64,
    });
    setCloudDocStore("tabs", (prev) => [...prev, doc]);
    setCloudDocStore("activeDocId", doc.doc_id);
    upsertRecentFile(doc.display_name, doc.bookmark_base64);
    return doc;
  } finally {
    setCloudDocStore("isSyncing", false);
  }
}

// 3. Atomic Save + Sync Back to Google Drive / OneDrive (with Stale Bookmark Rotation)
export async function saveActiveCloudDocument(): Promise<void> {
  const activeTab = cloudDocStore.tabs.find((t) => t.doc_id === cloudDocStore.activeDocId);
  if (!activeTab) return;

  setCloudDocStore("isSyncing", true);
  try {
    const refreshedBookmark = await invoke<string | null>("save_cloud_pdf", {
      docId: activeTab.doc_id,
      localPath: activeTab.local_path,
      bookmarkBase64: activeTab.bookmark_base64,
    });

    if (refreshedBookmark) {
      setCloudDocStore(
        "tabs",
        (t) => t.doc_id === activeTab.doc_id,
        "bookmark_base64",
        refreshedBookmark
      );
      upsertRecentFile(activeTab.display_name, refreshedBookmark);
    }
  } finally {
    setCloudDocStore("isSyncing", false);
  }
}

// 4. Close Tab -> Evict doc_cache & Delete Staged ActiveDocs File
export async function closeCloudDocument(docId: string): Promise<void> {
  const target = cloudDocStore.tabs.find((t) => t.doc_id === docId);
  if (!target) return;

  await invoke("close_cloud_pdf", {
    docId: target.doc_id,
    localPath: target.local_path,
  });

  const remaining = cloudDocStore.tabs.filter((t) => t.doc_id !== docId);
  setCloudDocStore("tabs", remaining);
  if (cloudDocStore.activeDocId === docId) {
    setCloudDocStore("activeDocId", remaining.at(-1)?.doc_id ?? null);
  }
}
