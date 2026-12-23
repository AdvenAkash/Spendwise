"""Record the initial ledger and subsequent financial mutations."""

from alembic import op

revision = "phase6_sync"
down_revision = "b270bb9d2519"
tables = ("categories", "accounts", "recurring_rules", "budgets", "transactions")


def upgrade():
    op.execute("""CREATE TABLE sync_changes(
 change_sequence BIGSERIAL PRIMARY KEY, user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 entity_type VARCHAR NOT NULL,entity_id UUID NOT NULL,operation VARCHAR NOT NULL,
 entity_version INTEGER NOT NULL,payload JSON NOT NULL,created_at TIMESTAMPTZ NOT NULL DEFAULT now())""")
    op.execute("CREATE INDEX ix_sync_changes_user_id ON sync_changes(user_id)")
    op.execute(
        "CREATE INDEX sync_entity ON sync_changes(user_id,entity_type,entity_id,change_sequence)"
    )
    op.execute("CREATE INDEX sync_cursor ON sync_changes(user_id,change_sequence)")
    op.execute("""CREATE FUNCTION record_financial_change() RETURNS trigger LANGUAGE plpgsql AS $$
 DECLARE obj jsonb; removed boolean;
 BEGIN
 IF TG_OP='DELETE' THEN
 IF NOT EXISTS (SELECT 1 FROM users WHERE id=OLD.user_id) THEN RETURN OLD; END IF;
 obj=to_jsonb(OLD);
 ELSE obj=to_jsonb(NEW); END IF;
 removed=TG_OP='DELETE' OR obj->>'deleted_at' IS NOT NULL;
 INSERT INTO sync_changes(user_id,entity_type,entity_id,operation,entity_version,payload)
 VALUES((obj->>'user_id')::uuid,TG_TABLE_NAME,(obj->>'id')::uuid,
 CASE WHEN removed THEN 'delete' ELSE 'upsert' END,
 (obj->>'version')::int+CASE WHEN TG_OP='DELETE' THEN 1 ELSE 0 END,obj-'user_id');
 RETURN NULL;
 END $$""")
    for table in tables:
        op.execute(f"LOCK TABLE {table} IN SHARE ROW EXCLUSIVE MODE")
        op.execute(f"""INSERT INTO sync_changes(user_id,entity_type,entity_id,operation,entity_version,payload)
 SELECT user_id,'{table}',id,CASE WHEN to_jsonb(t)->>'deleted_at' IS NULL THEN 'upsert' ELSE 'delete' END,version,to_jsonb(t)-'user_id' FROM {table} t""")
        op.execute(f"""CREATE TRIGGER sync_write AFTER INSERT OR UPDATE OR DELETE ON {table}
 FOR EACH ROW EXECUTE FUNCTION record_financial_change()""")


def downgrade():
    for table in tables:
        op.execute(f"DROP TRIGGER sync_write ON {table}")
    op.execute("DROP FUNCTION record_financial_change()")
    op.drop_table("sync_changes")
