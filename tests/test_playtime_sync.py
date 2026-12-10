"""Tests of playtime-sync: which session survives an overlap, and backups.

Run from the repo root: python3 -m unittest discover tests
"""
import sqlite3
import sys
import tempfile
import unittest
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path

# No __pycache__ next to the script: system_files is copied into the image
sys.dont_write_bytecode = True
SCRIPT = Path(__file__).resolve().parent.parent / "system_files/usr/bin/playtime-sync"
_loader = SourceFileLoader("playtime_sync", str(SCRIPT))
ps = module_from_spec(spec_from_loader("playtime_sync", _loader))
_loader.exec_module(ps)

# Tables of the Decky PlayTime database that the script reads and writes
SCHEMA = """
CREATE TABLE play_time(date_time TEXT, duration INT, game_id TEXT, migrated TEXT);
CREATE TABLE overall_time(game_id TEXT PRIMARY KEY, duration INT);
CREATE TABLE game_dict(game_id TEXT PRIMARY KEY, name TEXT);
CREATE TABLE game_association(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    parent_game_id TEXT NOT NULL,
    child_game_id TEXT NOT NULL UNIQUE,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE game_file_checksum(
    checksum_id INTEGER PRIMARY KEY AUTOINCREMENT,
    game_id TEXT NOT NULL, checksum TEXT NOT NULL, algorithm TEXT NOT NULL,
    chunk_size INTEGER NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    updated_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (game_id, checksum, algorithm));
"""


def make_db(path, sessions):
    conn = sqlite3.connect(path)
    conn.executescript(SCHEMA)
    for date_time, duration in sessions:
        conn.execute("INSERT INTO play_time VALUES (?, ?, 'g', NULL)", (date_time, duration))
    conn.execute("INSERT INTO game_dict VALUES ('g', 'Game')")
    conn.execute("INSERT INTO overall_time VALUES ('g', ?)", (sum(d for _, d in sessions),))
    conn.commit()
    conn.close()


def read(path):
    conn = sqlite3.connect(path)
    try:
        sessions = conn.execute("SELECT date_time, duration FROM play_time ORDER BY date_time").fetchall()
        total = conn.execute("SELECT duration FROM overall_time WHERE game_id = 'g'").fetchone()[0]
    finally:
        conn.close()
    return sessions, total


class Overlap(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.local = Path(self.dir.name, "local.db")
        self.remote = Path(self.dir.name, "remote.db")

    def tearDown(self):
        self.dir.cleanup()

    def merge(self, local, remote):
        make_db(self.local, local)
        make_db(self.remote, remote)
        ps.merge(self.local, self.remote, dry_run=False, quiet=True)
        return read(self.local)

    def test_longer_remote_session_replaces_local_one(self):
        # Streamed game: 1 h on this PC, 2 h on the other device, 30 min overlap
        sessions, total = self.merge([("2026-01-01T10:00:00", 3600)], [("2026-01-01T09:30:00", 7200)])
        self.assertEqual(sessions, [("2026-01-01T09:30:00", 7200)])
        self.assertEqual(total, 7200)

    def test_shorter_remote_session_is_not_imported(self):
        sessions, total = self.merge([("2026-01-01T10:00:00", 3600)], [("2026-01-01T10:30:00", 600)])
        self.assertEqual(sessions, [("2026-01-01T10:00:00", 3600)])
        self.assertEqual(total, 3600)

    def test_sessions_touching_at_midnight_are_both_kept(self):
        # The plugin splits a session at midnight: the halves overlap by under a minute
        sessions, total = self.merge([("2026-01-01T23:00:00", 3630)], [("2026-01-02T00:00:00", 1800)])
        self.assertEqual(len(sessions), 2)
        self.assertEqual(total, 5430)

    def test_same_session_is_not_imported_twice(self):
        sessions, total = self.merge([("2026-01-01T10:00:00", 3600)], [("2026-01-01T10:00:00", 3600)])
        self.assertEqual(sessions, [("2026-01-01T10:00:00", 3600)])
        self.assertEqual(total, 3600)


class Backup(unittest.TestCase):
    def test_two_backups_in_the_same_second_are_both_kept(self):
        with tempfile.TemporaryDirectory() as d:
            db = Path(d, "storage.db")
            make_db(db, [("2026-01-01T10:00:00", 3600)])
            ps.STATE_DIR = Path(d, "state")
            ps.backup(db, "123")
            ps.backup(db, "123")
            self.assertEqual(len(list((ps.STATE_DIR / "backups/123").glob("storage-*.db"))), 2)


if __name__ == "__main__":
    unittest.main()
