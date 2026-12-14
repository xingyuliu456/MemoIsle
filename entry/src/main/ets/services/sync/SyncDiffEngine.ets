import {
  ConflictItem,
  ManifestEntry,
  RemoteTreeEntry,
  SyncDiffPlan,
  SyncManifest
} from '../../models/SyncModels';

export class SyncDiffEngine {
  public static shouldIgnorePath(relPath: string): boolean {
    if (!relPath) {
      return true;
    }
    if (relPath === '.git' || relPath.startsWith('.git/')) {
      return true;
    }
    if (relPath.startsWith('.obsidian/workspace')) {
      return true;
    }
    return false;
  }

  public static computePlan(
    remoteTree: RemoteTreeEntry[],
    manifest: SyncManifest,
    localFilePaths: string[]
  ): SyncDiffPlan {
    const toPull: RemoteTreeEntry[] = [];
    const toDeleteLocally: string[] = [];
    const toPushCreate: string[] = [];
    const toPushUpdate: ManifestEntry[] = [];
    const toPushDelete: ManifestEntry[] = [];
    const conflicts: ConflictItem[] = [];

    const remoteMap = new Map<string, RemoteTreeEntry>();
    for (let i = 0; i < remoteTree.length; i++) {
      const item = remoteTree[i];
      if (item.type === 'blob' && !SyncDiffEngine.shouldIgnorePath(item.path)) {
        remoteMap.set(item.path, item);
      }
    }

    const localSet = new Set<string>();
    for (let i = 0; i < localFilePaths.length; i++) {
      const p = localFilePaths[i];
      if (!SyncDiffEngine.shouldIgnorePath(p)) {
        localSet.add(p);
      }
    }

    const manifestMap = new Map<string, ManifestEntry>();
    for (let i = 0; i < manifest.entries.length; i++) {
      const m = manifest.entries[i];
      manifestMap.set(m.path, m);
    }

    const allKnownPaths = new Set<string>();
    remoteMap.forEach((_v: RemoteTreeEntry, k: string) => allKnownPaths.add(k));
    localSet.forEach((k: string) => allKnownPaths.add(k));
    manifestMap.forEach((_v: ManifestEntry, k: string) => allKnownPaths.add(k));

    allKnownPaths.forEach((path: string) => {
      if (SyncDiffEngine.shouldIgnorePath(path)) {
        return;
      }

      const remote = remoteMap.get(path);
      const entry: ManifestEntry | undefined = manifestMap.get(path);
      const existsLocally = localSet.has(path);

      // Case 1: New remote file, never tracked locally
      if (remote && !entry) {
        if (existsLocally) {
          // Both created independently -> conflict
          conflicts.push({
            path,
            baseSha: '',
            remoteSha: remote.sha,
            localDirty: true,
            deletedLocally: false,
            deletedRemotely: false
          });
        } else {
          toPull.push(remote);
        }
        return;
      }

      // Case 2: New local file, not in manifest and not on remote
      if (!remote && (!entry || (!entry.remoteSha && !entry.deletedLocally)) && existsLocally) {
        toPushCreate.push(path);
        return;
      }

      if (!entry) {
        return;
      }

      // Case 3: Remote deleted the file
      if (!remote) {
        if (entry.deletedLocally || !existsLocally) {
          // Already deleted both sides, will just prune manifest
          return;
        }
        if (entry.dirty) {
          // Edited locally, deleted remotely -> conflict
          conflicts.push({
            path,
            baseSha: entry.remoteSha,
            remoteSha: '',
            localDirty: true,
            deletedLocally: false,
            deletedRemotely: true
          });
        } else {
          // Clean local file deleted remotely -> remove locally
          toDeleteLocally.push(path);
        }
        return;
      }

      // Case 4: File exists on remote AND in manifest
      const remoteChanged = remote.sha !== entry.remoteSha;

      if (entry.deletedLocally || !existsLocally) {
        if (remoteChanged) {
          // Deleted locally, modified remotely -> conflict
          conflicts.push({
            path,
            baseSha: entry.remoteSha,
            remoteSha: remote.sha,
            localDirty: false,
            deletedLocally: true,
            deletedRemotely: false
          });
        } else if (entry.deletedLocally) {
          // Intentional local delete on unmodified remote
          toPushDelete.push(entry);
        } else {
          // Missing locally without explicit delete (e.g. partial prior pull) -> re-pull
          toPull.push(remote);
        }
        return;
      }

      if (remoteChanged && entry.dirty) {
        conflicts.push({
          path,
          baseSha: entry.remoteSha,
          remoteSha: remote.sha,
          localDirty: true,
          deletedLocally: false,
          deletedRemotely: false
        });
      } else if (remoteChanged && !entry.dirty) {
        toPull.push(remote);
      } else if (!remoteChanged && entry.dirty) {
        toPushUpdate.push(entry);
      }
    });

    return {
      toPull,
      toDeleteLocally,
      toPushCreate,
      toPushUpdate,
      toPushDelete,
      conflicts
    };
  }
}
