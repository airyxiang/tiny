import json
import os
import shutil
import sqlite3
import sys
from datetime import datetime
from pathlib import Path
from typing import Optional

from core.database.models import ClipboardItem, TwoFactorSecret

APP_NAME = "clip-panel"
DB_FILENAME = "devbox.db"


def _resolve_data_dir() -> Path:
    custom_dir = os.environ.get("CLIP_PANEL_DATA_DIR")
    if custom_dir:
        return Path(custom_dir).expanduser()

    home = Path.home()
    if sys.platform == "darwin":
        return home / "Library" / "Application Support" / APP_NAME
    if sys.platform.startswith("win"):
        appdata = os.environ.get("APPDATA")
        return Path(appdata) / APP_NAME if appdata else home / APP_NAME

    state_home = os.environ.get("XDG_STATE_HOME")
    if state_home:
        return Path(state_home) / APP_NAME
    return home / ".local" / "state" / APP_NAME


def _resolve_legacy_db_path() -> Path:
    if getattr(sys, "frozen", False):
        app_root = Path(sys.executable).resolve().parents[2]
    else:
        app_root = Path(__file__).resolve().parents[2]
    return app_root.parent / "instance" / DB_FILENAME


class DB:
    def __init__(self):
        custom_db_path = os.environ.get("CLIP_PANEL_DB_PATH")
        if custom_db_path:
            db_path = Path(custom_db_path).expanduser()
            db_path.parent.mkdir(parents=True, exist_ok=True)
        else:
            data_dir = _resolve_data_dir()
            data_dir.mkdir(parents=True, exist_ok=True)
            db_path = data_dir / DB_FILENAME

            legacy_path = _resolve_legacy_db_path()
            if not db_path.exists() and legacy_path.exists():
                try:
                    shutil.copy2(legacy_path, db_path)
                except OSError:
                    pass

        self.db_path = str(db_path)

        self._init_db()

    def _init_db(self):
        with sqlite3.connect(self.db_path) as conn:
            conn.execute("""
                CREATE TABLE IF NOT EXISTS clipboard_items (
                    id INTEGER PRIMARY KEY,
                    content TEXT NOT NULL,
                    content_type TEXT NOT NULL,
                    timestamp TEXT NOT NULL,
                    tags TEXT,
                    pinned INTEGER DEFAULT 0
                );
            """)
            conn.execute("""
                CREATE TABLE IF NOT EXISTS favorite_items (
                    id INTEGER PRIMARY KEY,
                    content TEXT NOT NULL,
                    content_type TEXT NOT NULL,
                    timestamp TEXT NOT NULL,
                    tags TEXT,
                    pinned INTEGER DEFAULT 0
                );
            """)
            conn.execute("""
                CREATE TABLE IF NOT EXISTS two_factor_secrets (
                    id INTEGER PRIMARY KEY,
                    name TEXT NOT NULL,
                    secret TEXT NOT NULL,
                    issuer TEXT,
                    create_at DATETIME DEFAULT CURRENT_TIMESTAMP
                );
            """)
            conn.execute("""
                CREATE TABLE IF NOT EXISTS app_settings (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
            """)

    def get_setting(self, key: str) -> Optional[str]:
        with sqlite3.connect(self.db_path) as conn:
            cursor = conn.execute(
                "SELECT value FROM app_settings WHERE key = ?",
                (key,),
            )
            row = cursor.fetchone()
            if not row:
                return None
            return row[0]

    def set_setting(self, key: str, value: str) -> None:
        with sqlite3.connect(self.db_path) as conn:
            conn.execute(
                """
                INSERT INTO app_settings (key, value)
                VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value
                """,
                (key, value),
            )

    def save_item(self, item) -> int:
        with sqlite3.connect(self.db_path) as conn:
            if item.id is None:
                cursor = conn.execute(
                    """
                    INSERT INTO clipboard_items
                    (content, content_type, timestamp, tags, pinned)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                    (
                        item.content,
                        item.content_type,
                        item.timestamp.isoformat(),
                        json.dumps(item.tags),
                        1 if item.pinned else 0,
                    ),
                )
                return int(cursor.lastrowid)

            conn.execute(
                """
                INSERT INTO clipboard_items
                (id, content, content_type, timestamp, tags, pinned)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    item.id,
                    item.content,
                    item.content_type,
                    item.timestamp.isoformat(),
                    json.dumps(item.tags),
                    1 if item.pinned else 0,
                ),
            )
            return int(item.id)

    def load_items(self) -> [ClipboardItem]:
        with sqlite3.connect(self.db_path) as conn:
            cursor = conn.execute("""
                SELECT * FROM clipboard_items 
                ORDER BY CASE WHEN pinned = 1 THEN 0 ELSE 1 END, timestamp DESC
            """)
            items = []
            for row in cursor.fetchall():
                items.append(ClipboardItem(
                    id=row[0],
                    content=row[1],
                    content_type=row[2],
                    timestamp=datetime.fromisoformat(row[3]),
                    tags=json.loads(row[4]) if row[4] else [],
                    pinned=bool(row[5])
                ))
            return items

    def load_codes(self, code_id=None, name=None, issuer=None) -> [TwoFactorSecret]:
        with sqlite3.connect(self.db_path) as conn:
            query = "SELECT * FROM two_factor_secrets WHERE 1=1"
            params = []

            if code_id is not None:
                query += " AND id = ?"
                params.append(code_id)
            if name is not None:
                query += " AND name LIKE ?"
                params.append(f"%{name}%")
            if issuer is not None:
                query += " AND issuer LIKE ?"
                params.append(f"%{issuer}%")

            query += " ORDER BY name ASC"

            cursor = conn.execute(query, params)
            codes = []
            for row in cursor.fetchall():
                codes.append(TwoFactorSecret(
                    id=row[0],
                    name=row[1],
                    secret=row[2],
                    issuer=row[3]
                ))
            return codes

    def update_item(self, item):
        with sqlite3.connect(self.db_path) as conn:
            conn.execute("""
                UPDATE clipboard_items 
                SET content=?, content_type=?, timestamp=?, tags=?, pinned=?
                WHERE id=?
            """, (
                item.content,
                item.content_type,
                item.timestamp.isoformat(),
                json.dumps(item.tags),
                1 if item.pinned else 0,
                item.id
            ))

    def remove_item(self, item_id):
        with sqlite3.connect(self.db_path) as conn:
            conn.execute("DELETE FROM clipboard_items WHERE id=?", (item_id,))

    def save_favorite(self, item_id, tag):
        with sqlite3.connect(self.db_path) as conn:
            conn.execute("""
                INSERT INTO favorite_items 
                (content, content_type, timestamp, tags, pinned)
                select content, content_type, timestamp, ?, pinned
                from clipboard_items WHERE id = ?
            """, (
                json.dumps(tag), item_id
            ))

    def load_favorites(self) -> list:
        with sqlite3.connect(self.db_path) as conn:
            cursor = conn.execute("""
                SELECT * FROM favorite_items 
                ORDER BY timestamp DESC
            """)
            items = []
            for row in cursor.fetchall():
                items.append(ClipboardItem(
                    id=row[0],
                    content=row[1],
                    content_type=row[2],
                    timestamp=datetime.fromisoformat(row[3]),
                    tags=json.loads(row[4]) if row[4] else [],
                    pinned=bool(row[5])
                ))
            return items

    def remove_favorite(self, item_id):
        """通过标签删除收藏项"""
        with sqlite3.connect(self.db_path) as conn:
            conn.execute("""
                DELETE FROM favorite_items 
                WHERE id = ?
            """, (item_id,))

    def update_favorite_tag_by_id(self, item_id, new_tag):
        """更新收藏标签"""
        with sqlite3.connect(self.db_path) as conn:
            conn.execute("""
                UPDATE favorite_items
                SET tags = ?
                WHERE id = ?
            """, (json.dumps(new_tag), item_id))

    def save_code(self, code: TwoFactorSecret):
        with sqlite3.connect(self.db_path) as conn:
            conn.execute("""
                INSERT INTO two_factor_secrets
                (name, secret, issuer)
                VALUES (?,?,?)
            """, (
                code.name,
                code.secret,
                code.issuer
            ))

    def add_code(self, name, secret, issuer):
        with sqlite3.connect(self.db_path) as conn:
            conn.execute("""
                INSERT INTO two_factor_secrets
                (name, secret, issuer)
                VALUES (?,?,?)
            """, (
                name,
                secret,
                issuer
            ))

    def remove_code(self, code_id):
        with sqlite3.connect(self.db_path) as conn:
            conn.execute("DELETE FROM two_factor_secrets WHERE id=?", (code_id,))
