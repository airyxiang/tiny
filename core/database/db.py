import json
import os
import sqlite3
import sys
from datetime import datetime
from typing import Optional

from core.database.models import ClipboardItem, TwoFactorSecret


class DB:
    def __init__(self):
        # 确定应用根目录
        if getattr(sys, 'frozen', False):
            # 打包应用的情况
            app_root = os.path.dirname(os.path.dirname(os.path.dirname(sys.executable)))
        else:
            # 开发环境的情况
            app_root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

        # 创建 instance 目录（与工程目录同级）
        instance_dir = os.path.join(os.path.dirname(app_root), 'instance')
        if not os.path.exists(instance_dir):
            os.makedirs(instance_dir)

        # 设置数据库路径
        self.db_path = os.path.join(instance_dir, 'devbox.db')

        # 如果数据库不存在，且应用是打包状态，从资源目录复制初始数据库
        # if not os.path.exists(self.db_path) and getattr(sys, 'frozen', False):
        #     resource_db = os.path.join(os.path.dirname(sys.executable), '..', 'Resources', 'devbox.db')
        #     if os.path.exists(resource_db):
        #         import shutil
        #         shutil.copy2(resource_db, self.db_path)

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
