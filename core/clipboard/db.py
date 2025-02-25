import sqlite3
import json


class ClipboardDB:
    def __init__(self, db_path="instance/clipboard.db"):
        self.db_path = db_path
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
                )
            """)

    def save_item(self, item):
        with sqlite3.connect(self.db_path) as conn:
            conn.execute("""
                INSERT INTO clipboard_items 
                (id, content, content_type, timestamp, tags, pinned)
                VALUES (?, ?, ?, ?, ?, ?)
            """, (
                item.id,
                item.content,
                item.content_type,
                item.timestamp.isoformat(),
                json.dumps(item.tags),
                1 if item.pinned else 0
            ))

    def load_items(self):
        with sqlite3.connect(self.db_path) as conn:
            cursor = conn.execute("""
                SELECT * FROM clipboard_items 
                ORDER BY timestamp DESC
            """)
            return cursor.fetchall()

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
