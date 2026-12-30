# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[7.2].define(version: 2026_12_30_120100) do
  create_schema "_heroku"

  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_stat_statements"
  enable_extension "plpgsql"

  create_table "abandoned_checkouts", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "customer_id"
    t.string "shopify_checkout_id", null: false
    t.string "shopify_checkout_token"
    t.string "email"
    t.string "phone"
    t.decimal "total_price", precision: 12, scale: 2
    t.string "currency"
    t.datetime "checkout_created_at"
    t.datetime "checkout_updated_at"
    t.string "recovery_url"
    t.datetime "completed_at"
    t.jsonb "line_items", default: []
    t.datetime "first_notified_at"
    t.text "first_message_sent"
    t.string "first_coupon_code"
    t.datetime "second_notified_at"
    t.text "second_message_sent"
    t.string "second_coupon_code"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "slug"
    t.string "whatsapp_provider"
    t.string "skip_reason"
    t.string "whatsapp_message_id"
    t.string "whatsapp_status"
    t.datetime "whatsapp_status_at"
    t.string "whatsapp_error"
    t.string "customer_name"
    t.bigint "whatsapp_template_id"
    t.integer "link_clicks", default: 0, null: false
    t.datetime "link_first_clicked_at"
    t.datetime "link_last_clicked_at"
    t.index ["client_id", "shopify_checkout_id"], name: "index_abandoned_checkouts_on_client_and_shopify_id", unique: true
    t.index ["client_id"], name: "index_abandoned_checkouts_on_client_id"
    t.index ["customer_id"], name: "index_abandoned_checkouts_on_customer_id"
    t.index ["slug"], name: "index_abandoned_checkouts_on_slug", unique: true
    t.index ["whatsapp_message_id"], name: "index_abandoned_checkouts_on_whatsapp_message_id"
    t.index ["whatsapp_template_id"], name: "index_abandoned_checkouts_on_whatsapp_template_id"
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ad_cost_snapshots", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "platform", null: false
    t.integer "year", null: false
    t.integer "month", null: false
    t.decimal "cost", precision: 12, scale: 2, default: "0.0", null: false
    t.datetime "fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "platform", "year", "month"], name: "index_ad_cost_snapshots_on_client_platform_month", unique: true
    t.index ["client_id"], name: "index_ad_cost_snapshots_on_client_id"
  end

  create_table "ad_costs", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "platform", null: false
    t.string "name", null: false
    t.date "start_date", null: false
    t.date "end_date", null: false
    t.decimal "amount", precision: 12, scale: 2, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "platform"], name: "index_ad_costs_on_client_id_and_platform"
    t.index ["client_id", "start_date", "end_date"], name: "index_ad_costs_on_client_id_and_start_date_and_end_date"
    t.index ["client_id"], name: "index_ad_costs_on_client_id"
  end

  create_table "attempts", force: :cascade do |t|
    t.bigint "kinds"
    t.bigint "status"
    t.text "requisition"
    t.text "params"
    t.string "error"
    t.string "status_code"
    t.string "message"
    t.string "exception"
    t.string "classification"
    t.string "cause"
    t.string "url"
    t.string "user"
    t.integer "bling_order_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "automation_actions", force: :cascade do |t|
    t.bigint "automation_id", null: false
    t.bigint "customer_id", null: false
    t.bigint "order_id"
    t.integer "kind", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.text "message_sent"
    t.datetime "notified_at"
    t.text "response"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "slug"
    t.index ["automation_id", "kind"], name: "index_automation_actions_on_automation_id_and_kind"
    t.index ["automation_id", "status"], name: "index_automation_actions_on_automation_id_and_status"
    t.index ["automation_id"], name: "index_automation_actions_on_automation_id"
    t.index ["customer_id"], name: "index_automation_actions_on_customer_id"
    t.index ["notified_at"], name: "index_automation_actions_on_notified_at"
    t.index ["order_id"], name: "index_automation_actions_on_order_id"
    t.index ["slug"], name: "index_automation_actions_on_slug", unique: true
  end

  create_table "automations", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "name", null: false
    t.integer "kind", default: 0, null: false
    t.text "message"
    t.integer "days_after_purchase", default: 7
    t.date "start_date"
    t.date "end_date"
    t.boolean "active", default: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "filters", default: {}, null: false
    t.integer "max_sends"
    t.integer "interval_days"
    t.integer "send_delay_minutes"
    t.boolean "include_coupon", default: false, null: false
    t.boolean "resend_enabled", default: false, null: false
    t.integer "resend_delay_hours"
    t.text "resend_message"
    t.boolean "resend_include_coupon", default: false, null: false
    t.string "coupon_code"
    t.string "resend_coupon_code"
    t.string "slug"
    t.string "test_phone"
    t.bigint "whatsapp_template_id"
    t.string "test_email"
    t.datetime "activated_at"
    t.datetime "orders_checked_at"
    t.index ["client_id", "kind"], name: "index_automations_on_client_id_and_kind"
    t.index ["client_id"], name: "index_automations_on_client_id"
    t.index ["filters"], name: "index_automations_on_filters", using: :gin
    t.index ["slug"], name: "index_automations_on_slug", unique: true
    t.index ["start_date", "end_date"], name: "index_automations_on_start_date_and_end_date"
    t.index ["whatsapp_template_id"], name: "index_automations_on_whatsapp_template_id"
  end

  create_table "back_in_stock_alerts", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "shopify_product_id", null: false
    t.bigint "shopify_variant_id", null: false
    t.bigint "shopify_customer_id"
    t.string "product_handle", null: false
    t.string "product_title"
    t.string "variant_title"
    t.string "sku"
    t.decimal "price", precision: 10, scale: 2
    t.string "image_url"
    t.string "email", null: false
    t.string "phone"
    t.string "status", default: "pending", null: false
    t.datetime "notified_at"
    t.datetime "consented_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "cancelled_at"
    t.datetime "checked_at"
    t.index "client_id, shopify_variant_id, lower((email)::text)", name: "idx_bis_alerts_pending_unique", unique: true, where: "((status)::text = 'pending'::text)"
    t.index ["client_id", "status"], name: "index_back_in_stock_alerts_on_client_id_and_status"
    t.index ["status", "client_id", "product_handle"], name: "idx_bis_alerts_restock"
  end

  create_table "back_in_stock_settings", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.boolean "active", default: true, null: false
    t.string "public_token", null: false
    t.string "button_text", default: "Me avise quando voltar ao estoque", null: false
    t.string "modal_title", default: "Avise-me quando chegar", null: false
    t.string "accent_color", default: "#111111", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "only_marked_products", default: false, null: false
    t.bigint "email_template_id"
    t.index ["client_id"], name: "index_back_in_stock_settings_on_client_id", unique: true
    t.index ["email_template_id"], name: "index_back_in_stock_settings_on_email_template_id"
    t.index ["public_token"], name: "index_back_in_stock_settings_on_public_token", unique: true
  end

  create_table "billing_charges", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.date "month", null: false
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.date "due_date"
    t.string "status", default: "pending", null: false
    t.string "asaas_payment_id"
    t.string "invoice_url"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "month"], name: "index_billing_charges_on_client_id_and_month", unique: true
    t.index ["client_id"], name: "index_billing_charges_on_client_id"
  end

  create_table "busca_frete_clients", force: :cascade do |t|
    t.string "shop_domain", null: false
    t.text "access_token"
    t.string "scopes"
    t.string "shop_name"
    t.string "shop_email"
    t.boolean "dev_store", default: false, null: false
    t.string "status", default: "pending_plan", null: false
    t.string "plan_key"
    t.integer "quota_limit", default: 0, null: false
    t.integer "quotes_used", default: 0, null: false
    t.datetime "cycle_started_at"
    t.datetime "cycle_ends_at"
    t.string "subscription_gid"
    t.string "pending_plan_key"
    t.datetime "alert_80_sent_at"
    t.datetime "alert_100_sent_at"
    t.datetime "installed_at"
    t.datetime "uninstalled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "refresh_token"
    t.datetime "access_token_expires_at"
    t.datetime "refresh_token_expires_at"
    t.index ["shop_domain"], name: "index_busca_frete_clients_on_shop_domain", unique: true
    t.index ["status"], name: "index_busca_frete_clients_on_status"
  end

  create_table "busca_frete_custom_plans", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.integer "quota_limit", null: false
    t.decimal "price_usd", precision: 10, scale: 2, null: false
    t.bigint "created_by_user_id"
    t.string "status", default: "offered", null: false
    t.text "confirmation_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_busca_frete_custom_plans_on_client_id"
  end

  create_table "busca_frete_provider_credentials", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "provider", null: false
    t.boolean "enabled", default: false, null: false
    t.string "environment", default: "production", null: false
    t.text "credentials"
    t.jsonb "known_services", default: [], null: false
    t.datetime "last_test_at"
    t.boolean "last_test_ok"
    t.string "last_test_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "provider"], name: "idx_on_client_id_provider_d0292cf686", unique: true
    t.index ["client_id"], name: "index_busca_frete_provider_credentials_on_client_id"
  end

  create_table "busca_frete_quote_attempt_providers", force: :cascade do |t|
    t.bigint "quote_attempt_id", null: false
    t.string "provider", null: false
    t.boolean "ok", default: false, null: false
    t.integer "http_status"
    t.integer "duration_ms"
    t.integer "services_count", default: 0, null: false
    t.jsonb "raw_services", default: [], null: false
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["quote_attempt_id"], name: "index_busca_frete_quote_attempt_providers_on_quote_attempt_id"
  end

  create_table "busca_frete_quote_attempts", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "origin", null: false
    t.string "destination_cep"
    t.jsonb "items", default: [], null: false
    t.decimal "invoice_value", precision: 12, scale: 2
    t.string "outcome", null: false
    t.boolean "counted", default: false, null: false
    t.jsonb "options_returned", default: [], null: false
    t.integer "options_count", default: 0, null: false
    t.integer "duration_ms"
    t.string "visitor_hash"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "created_at"], name: "index_busca_frete_quote_attempts_on_client_id_and_created_at"
    t.index ["client_id", "outcome"], name: "index_busca_frete_quote_attempts_on_client_id_and_outcome"
  end

  create_table "busca_frete_settings", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "origin_cep"
    t.integer "extra_days", default: 0, null: false
    t.decimal "extra_price_fixed", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "extra_price_percent", precision: 6, scale: 2, default: "0.0", null: false
    t.jsonb "hidden_services", default: [], null: false
    t.jsonb "service_renames", default: {}, null: false
    t.string "display_mode", default: "all", null: false
    t.decimal "free_shipping_threshold", precision: 10, scale: 2
    t.string "free_shipping_label", default: "Frete grátis", null: false
    t.string "delivery_format", default: "days", null: false
    t.boolean "include_cart_on_product", default: false, null: false
    t.decimal "default_weight_kg", precision: 8, scale: 3, default: "0.3", null: false
    t.decimal "default_length_cm", precision: 8, scale: 1, default: "16.0", null: false
    t.decimal "default_width_cm", precision: 8, scale: 1, default: "11.0", null: false
    t.decimal "default_height_cm", precision: 8, scale: 1, default: "2.0", null: false
    t.string "drawer_title", default: "Calcular frete", null: false
    t.string "drawer_button_text", default: "Calcular", null: false
    t.string "drawer_primary_color", default: "#1A7FE0", null: false
    t.string "drawer_text_color", default: "#FFFFFF", null: false
    t.integer "drawer_border_radius", default: 8, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_busca_frete_settings_on_client_id", unique: true
  end

  create_table "campaign_messages", force: :cascade do |t|
    t.bigint "campaign_id", null: false
    t.string "channel", default: "email", null: false
    t.bigint "email_template_id"
    t.bigint "whatsapp_template_id"
    t.datetime "send_at"
    t.integer "position", default: 0, null: false
    t.string "status", default: "draft", null: false
    t.string "note"
    t.datetime "next_run_at"
    t.datetime "audience_frozen_at"
    t.integer "recipients_count"
    t.integer "sent_count", default: 0, null: false
    t.integer "failed_count", default: 0, null: false
    t.integer "blocked_count", default: 0, null: false
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "continuous_until"
    t.index ["campaign_id"], name: "index_campaign_messages_on_campaign_id"
    t.index ["email_template_id"], name: "index_campaign_messages_on_email_template_id"
    t.index ["status", "next_run_at"], name: "index_campaign_messages_on_status_and_next_run_at"
    t.index ["whatsapp_template_id"], name: "index_campaign_messages_on_whatsapp_template_id"
  end

  create_table "campaign_recipients", force: :cascade do |t|
    t.bigint "campaign_id", null: false
    t.bigint "customer_id"
    t.string "email"
    t.string "name"
    t.string "status", default: "pending", null: false
    t.text "error"
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "campaign_message_id"
    t.string "channel", default: "email", null: false
    t.string "phone"
    t.string "provider_message_id"
    t.string "delivery_status"
    t.datetime "delivery_status_at"
    t.string "delivery_error"
    t.index ["campaign_id", "status"], name: "index_campaign_recipients_on_campaign_id_and_status"
    t.index ["campaign_id"], name: "index_campaign_recipients_on_campaign_id"
    t.index ["campaign_message_id", "email"], name: "index_campaign_recipients_unique_email", unique: true, where: "((channel)::text = 'email'::text)"
    t.index ["campaign_message_id", "phone"], name: "index_campaign_recipients_unique_phone", unique: true, where: "((channel)::text = 'whatsapp'::text)"
    t.index ["campaign_message_id", "status"], name: "index_campaign_recipients_on_campaign_message_id_and_status"
    t.index ["campaign_message_id"], name: "index_campaign_recipients_on_campaign_message_id"
    t.index ["customer_id"], name: "index_campaign_recipients_on_customer_id"
    t.index ["provider_message_id"], name: "index_campaign_recipients_on_provider_message_id"
  end

  create_table "campaign_segments", force: :cascade do |t|
    t.bigint "campaign_id", null: false
    t.bigint "segment_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["campaign_id", "segment_id"], name: "index_campaign_segments_on_campaign_id_and_segment_id", unique: true
    t.index ["campaign_id"], name: "index_campaign_segments_on_campaign_id"
    t.index ["segment_id"], name: "index_campaign_segments_on_segment_id"
  end

  create_table "campaigns", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "email_template_id"
    t.bigint "segment_id"
    t.bigint "created_by_id"
    t.string "name", default: "", null: false
    t.string "status", default: "draft", null: false
    t.string "send_mode", default: "now", null: false
    t.datetime "scheduled_at"
    t.integer "window_days", default: [], null: false, array: true
    t.string "window_from", default: "08:00", null: false
    t.string "window_to", default: "12:00", null: false
    t.datetime "audience_frozen_at"
    t.integer "recipients_count"
    t.integer "sent_count", default: 0, null: false
    t.integer "failed_count", default: 0, null: false
    t.integer "blocked_count", default: 0, null: false
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "channel", default: "email", null: false
    t.datetime "next_run_at"
    t.datetime "published_at"
    t.integer "acknowledged_not_subscribed"
    t.bigint "published_by_id"
    t.boolean "email_enabled", default: true, null: false
    t.boolean "whatsapp_enabled", default: false, null: false
    t.index ["client_id", "status"], name: "index_campaigns_on_client_id_and_status"
    t.index ["client_id"], name: "index_campaigns_on_client_id"
    t.index ["created_by_id"], name: "index_campaigns_on_created_by_id"
    t.index ["email_template_id"], name: "index_campaigns_on_email_template_id"
    t.index ["published_by_id"], name: "index_campaigns_on_published_by_id"
    t.index ["segment_id"], name: "index_campaigns_on_segment_id"
    t.index ["status", "next_run_at"], name: "index_campaigns_on_status_and_next_run_at"
  end

  create_table "clients", force: :cascade do |t|
    t.string "name"
    t.string "email"
    t.boolean "active", default: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "shopify_shop_url"
    t.string "shopify_access_token"
    t.string "zapi_instance_id"
    t.string "zapi_instance_token"
    t.string "zapi_client_token"
    t.string "meta_access_token"
    t.string "meta_ad_account_id"
    t.string "google_ads_customer_id"
    t.string "google_ads_refresh_token"
    t.datetime "google_ads_connected_at"
    t.string "shopify_api_key"
    t.string "shopify_api_secret"
    t.datetime "orders_synced_at"
    t.datetime "refunds_synced_at"
    t.string "site_url"
    t.string "email_sending_domain"
    t.string "ses_verification_status", default: "unverified", null: false
    t.string "ses_dkim_tokens", default: [], null: false, array: true
    t.datetime "ses_verified_at"
    t.string "slug"
    t.string "shopify_storefront_token"
    t.string "whatsapp_cloud_phone_number_id"
    t.string "whatsapp_cloud_business_account_id"
    t.text "whatsapp_cloud_access_token"
    t.string "plan_name"
    t.decimal "plan_price", precision: 10, scale: 2
    t.integer "daily_whatsapp_limit"
    t.integer "daily_email_limit"
    t.string "billing_document"
    t.string "asaas_customer_id"
    t.string "sales_channels", default: [], null: false, array: true
    t.string "sales_locations", default: [], null: false, array: true
    t.datetime "customers_synced_at"
    t.string "billing_email"
    t.string "billing_phone"
    t.string "cart_link_domain"
    t.datetime "inventory_synced_at"
    t.string "nuvemshop_store_id"
    t.text "nuvemshop_access_token"
    t.datetime "nuvemshop_connected_at"
    t.string "nuvemshop_store_url"
    t.datetime "nuvemshop_synced_at"
    t.string "shopify_app_modules", default: [], null: false, array: true
    t.jsonb "pre_sale_settings", default: {}, null: false
    t.text "shopify_refresh_token"
    t.datetime "shopify_token_expires_at"
    t.datetime "shopify_refresh_token_expires_at"
    t.text "wishlist_secret"
    t.string "email_reply_to"
    t.index ["cart_link_domain"], name: "index_clients_on_cart_link_domain", unique: true
    t.index ["nuvemshop_store_id"], name: "index_clients_on_nuvemshop_store_id", unique: true, where: "(nuvemshop_store_id IS NOT NULL)"
    t.index ["shopify_shop_url"], name: "index_clients_on_shopify_shop_url", unique: true
    t.index ["slug"], name: "index_clients_on_slug", unique: true
  end

  create_table "conversion_insights", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.date "week_start", null: false
    t.text "body", null: false
    t.jsonb "metrics", default: {}, null: false
    t.string "model"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "week_start"], name: "index_conversion_insights_on_client_id_and_week_start", unique: true
    t.index ["client_id"], name: "index_conversion_insights_on_client_id"
  end

  create_table "custom_automation_runs", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "user_id"
    t.string "kind", null: false
    t.string "status", default: "pending", null: false
    t.date "period_start", null: false
    t.date "period_end", null: false
    t.string "order_filter", null: false
    t.decimal "price_percentage", precision: 5, scale: 2, null: false
    t.integer "orders_count", default: 0, null: false
    t.decimal "total_value", precision: 14, scale: 2, default: "0.0", null: false
    t.jsonb "items", default: [], null: false
    t.jsonb "warnings", default: [], null: false
    t.string "tiny_note_id"
    t.string "tiny_note_number"
    t.text "tiny_response"
    t.text "error_message"
    t.datetime "emitted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "kind", "created_at"], name: "idx_on_client_id_kind_created_at_22125b7406"
    t.index ["client_id"], name: "index_custom_automation_runs_on_client_id"
    t.index ["user_id"], name: "index_custom_automation_runs_on_user_id"
  end

  create_table "custom_automation_settings", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "kind", null: false
    t.jsonb "settings", default: {}, null: false
    t.datetime "last_run_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "kind"], name: "index_custom_automation_settings_on_client_id_and_kind", unique: true
    t.index ["client_id"], name: "index_custom_automation_settings_on_client_id"
  end

  create_table "customer_profiles", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "customer_id", null: false
    t.string "name"
    t.string "email"
    t.string "phone"
    t.string "city"
    t.string "state"
    t.integer "orders_count", default: 0, null: false
    t.decimal "total_spent", precision: 12, scale: 2, default: "0.0", null: false
    t.decimal "avg_ticket", precision: 12, scale: 2, default: "0.0", null: false
    t.decimal "last_order_total", precision: 12, scale: 2
    t.integer "coupons_used", default: 0, null: false
    t.datetime "first_order_at"
    t.datetime "last_order_at"
    t.integer "r_score"
    t.integer "f_score"
    t.integer "m_score"
    t.string "rfm_segment"
    t.datetime "refreshed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "email_marketing_state"
    t.bigint "merged_customer_ids", default: [], null: false, array: true
    t.index ["client_id", "customer_id"], name: "index_customer_profiles_on_client_id_and_customer_id", unique: true
    t.index ["client_id", "email_marketing_state"], name: "index_customer_profiles_on_client_id_and_email_marketing_state"
    t.index ["client_id", "last_order_at"], name: "index_customer_profiles_on_client_id_and_last_order_at"
    t.index ["client_id", "rfm_segment"], name: "index_customer_profiles_on_client_id_and_rfm_segment"
    t.index ["client_id", "total_spent"], name: "index_customer_profiles_on_client_id_and_total_spent"
    t.index ["client_id"], name: "index_customer_profiles_on_client_id"
    t.index ["customer_id"], name: "index_customer_profiles_on_customer_id"
  end

  create_table "customer_wishlists", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "shopify_customer_id", null: false
    t.string "product_ids", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "shopify_synced_at"
    t.string "shopify_error"
    t.index ["client_id", "shopify_customer_id"], name: "index_customer_wishlists_on_client_id_and_shopify_customer_id", unique: true
    t.index ["client_id"], name: "index_customer_wishlists_on_client_id"
  end

  create_table "customers", force: :cascade do |t|
    t.string "shopify_customer_id"
    t.string "name"
    t.string "email"
    t.string "phone"
    t.string "first_name"
    t.string "last_name"
    t.string "currency"
    t.text "tags"
    t.integer "orders_count"
    t.decimal "total_spent", precision: 12, scale: 2
    t.boolean "verified_email"
    t.boolean "tax_exempt"
    t.datetime "shopify_created_at"
    t.datetime "shopify_updated_at"
    t.string "default_address_name"
    t.string "default_address_company"
    t.string "default_address_phone"
    t.string "default_address_address1"
    t.string "default_address_address2"
    t.string "default_address_city"
    t.string "default_address_province"
    t.string "default_address_country"
    t.string "default_address_zip"
    t.string "default_address_country_code"
    t.string "default_address_province_code"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "addresses", default: [], null: false
    t.string "email_marketing_state"
    t.bigint "client_id"
    t.index ["client_id"], name: "index_customers_on_client_id"
    t.index ["email"], name: "index_customers_on_email"
    t.index ["shopify_customer_id"], name: "index_customers_on_shopify_customer_id", unique: true
  end

  create_table "email_events", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "source", null: false
    t.bigint "campaign_id"
    t.bigint "campaign_recipient_id"
    t.bigint "back_in_stock_alert_id"
    t.string "event_type", null: false
    t.string "bounce_type"
    t.text "link"
    t.string "ses_message_id", null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.bigint "order_confirmation_delivery_id"
    t.bigint "flow_delivery_id"
    t.index "ses_message_id, event_type, occurred_at, COALESCE(link, ''::text)", name: "index_email_events_uniqueness", unique: true
    t.index ["back_in_stock_alert_id"], name: "index_email_events_on_back_in_stock_alert_id"
    t.index ["campaign_id", "event_type"], name: "index_email_events_on_campaign_id_and_event_type"
    t.index ["campaign_id"], name: "index_email_events_on_campaign_id"
    t.index ["campaign_recipient_id"], name: "index_email_events_on_campaign_recipient_id"
    t.index ["client_id", "source", "event_type", "occurred_at"], name: "idx_on_client_id_source_event_type_occurred_at_7ae9f738a7"
    t.index ["client_id"], name: "index_email_events_on_client_id"
    t.index ["flow_delivery_id"], name: "index_email_events_on_flow_delivery_id"
    t.index ["order_confirmation_delivery_id"], name: "idx_email_events_order_confirmation"
  end

  create_table "email_suppressions", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "email", null: false
    t.string "source", default: "unsubscribe_link", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "email_template_id"
    t.index ["client_id", "email"], name: "index_email_suppressions_on_client_id_and_email", unique: true
    t.index ["client_id"], name: "index_email_suppressions_on_client_id"
    t.index ["email_template_id"], name: "index_email_suppressions_on_email_template_id"
  end

  create_table "email_templates", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "name", null: false
    t.string "subject", null: false
    t.string "heading"
    t.text "body"
    t.string "button_text"
    t.string "button_url"
    t.string "coupon_code"
    t.string "accent_color", default: "#7c3aed", null: false
    t.string "layout", default: "image_top", null: false
    t.integer "trigger_kind", default: 0, null: false
    t.jsonb "trigger_config", default: {}, null: false
    t.boolean "active", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "blocks", default: [], null: false
    t.jsonb "design", default: {}, null: false
    t.index ["client_id"], name: "index_email_templates_on_client_id"
  end

  create_table "flow_deliveries", force: :cascade do |t|
    t.bigint "flow_run_id", null: false
    t.bigint "flow_id", null: false
    t.bigint "client_id", null: false
    t.string "step_id", null: false
    t.string "channel", null: false
    t.string "status", null: false
    t.string "email"
    t.string "phone"
    t.string "provider_message_id"
    t.text "error"
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "channel", "sent_at"], name: "index_flow_deliveries_on_client_id_and_channel_and_sent_at"
    t.index ["client_id"], name: "index_flow_deliveries_on_client_id"
    t.index ["flow_id", "step_id", "status"], name: "index_flow_deliveries_on_flow_id_and_step_id_and_status"
    t.index ["flow_id"], name: "index_flow_deliveries_on_flow_id"
    t.index ["flow_run_id", "step_id"], name: "index_flow_deliveries_on_flow_run_id_and_step_id", unique: true
    t.index ["flow_run_id"], name: "index_flow_deliveries_on_flow_run_id"
  end

  create_table "flow_runs", force: :cascade do |t|
    t.bigint "flow_id", null: false
    t.bigint "client_id", null: false
    t.bigint "customer_profile_id"
    t.bigint "abandoned_checkout_id"
    t.string "email"
    t.string "phone"
    t.string "name"
    t.string "current_step_id"
    t.datetime "next_run_at"
    t.string "status", default: "active", null: false
    t.string "exit_reason"
    t.datetime "entered_at", null: false
    t.datetime "finished_at"
    t.jsonb "path", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["abandoned_checkout_id"], name: "index_flow_runs_on_abandoned_checkout_id"
    t.index ["client_id"], name: "index_flow_runs_on_client_id"
    t.index ["customer_profile_id"], name: "index_flow_runs_on_customer_profile_id"
    t.index ["flow_id", "abandoned_checkout_id"], name: "index_flow_runs_active_checkout", unique: true, where: "((status)::text = 'active'::text)"
    t.index ["flow_id", "customer_profile_id"], name: "index_flow_runs_active_profile", unique: true, where: "((status)::text = 'active'::text)"
    t.index ["flow_id"], name: "index_flow_runs_on_flow_id"
    t.index ["status", "next_run_at"], name: "index_flow_runs_on_status_and_next_run_at"
  end

  create_table "flow_segment_members", force: :cascade do |t|
    t.bigint "flow_id", null: false
    t.bigint "customer_profile_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["flow_id", "customer_profile_id"], name: "index_flow_segment_members_on_flow_id_and_customer_profile_id", unique: true
  end

  create_table "flows", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "name", null: false
    t.string "status", default: "draft", null: false
    t.string "trigger_type", null: false
    t.jsonb "trigger_config", default: {}, null: false
    t.boolean "exit_on_purchase", default: true, null: false
    t.jsonb "definition", default: {}, null: false
    t.string "test_email"
    t.string "test_phone"
    t.datetime "activated_at"
    t.datetime "enrolled_until"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "status"], name: "index_flows_on_client_id_and_status"
    t.index ["client_id"], name: "index_flows_on_client_id"
  end

  create_table "goals", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.integer "year", null: false
    t.integer "month", null: false
    t.decimal "revenue_target", precision: 12, scale: 2
    t.decimal "roas_target", precision: 6, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "avg_ticket_target", precision: 12, scale: 2
    t.decimal "conversion_rate_target", precision: 6, scale: 2
    t.decimal "cac_target", precision: 12, scale: 2
    t.decimal "tagged_revenue_target", precision: 12, scale: 2
    t.string "tagged_revenue_tag"
    t.index ["client_id", "year", "month"], name: "index_goals_on_client_id_and_year_and_month", unique: true
    t.index ["client_id"], name: "index_goals_on_client_id"
  end

  create_table "integration_users", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "api_secret", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "client_id", null: false
    t.index ["client_id"], name: "index_integration_users_on_client_id"
    t.index ["slug"], name: "index_integration_users_on_slug", unique: true
  end

  create_table "landing_page_leads", force: :cascade do |t|
    t.bigint "landing_page_id", null: false
    t.string "name", null: false
    t.string "email", null: false
    t.string "phone"
    t.string "utm_source"
    t.string "utm_medium"
    t.string "utm_campaign"
    t.string "utm_content"
    t.string "utm_term"
    t.boolean "existing_customer", default: false, null: false
    t.string "shopify_customer_id"
    t.string "status", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["landing_page_id", "email"], name: "index_landing_page_leads_on_landing_page_id_and_email", unique: true
    t.index ["landing_page_id"], name: "index_landing_page_leads_on_landing_page_id"
  end

  create_table "landing_pages", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "name", null: false
    t.string "path_prefix", null: false
    t.string "slug", null: false
    t.string "template", null: false
    t.boolean "active", default: false, null: false
    t.datetime "ends_at"
    t.string "product_handles", default: [], null: false, array: true
    t.integer "views_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "chain_breaks_count", default: 0, null: false
    t.jsonb "storefront_cache", default: {}, null: false
    t.datetime "storefront_synced_at"
    t.index ["client_id"], name: "index_landing_pages_on_client_id"
    t.index ["path_prefix", "slug"], name: "index_landing_pages_on_path_prefix_and_slug", unique: true
  end

  create_table "locations", force: :cascade do |t|
    t.string "slug"
    t.string "name"
    t.decimal "kpi_ratio", precision: 10, scale: 4
    t.datetime "kpi_updated_at"
    t.string "shopify_location_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "client_id"
    t.index ["client_id"], name: "index_locations_on_client_id"
    t.index ["shopify_location_id"], name: "index_locations_on_shopify_location_id", unique: true
    t.index ["slug"], name: "index_locations_on_slug", unique: true
  end

  create_table "message_usages", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "channel", null: false
    t.date "day", null: false
    t.integer "count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "channel", "day"], name: "index_message_usages_on_client_id_and_channel_and_day", unique: true
    t.index ["client_id"], name: "index_message_usages_on_client_id"
  end

  create_table "order_confirmation_deliveries", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "order_confirmation_message_id"
    t.string "channel", null: false
    t.string "shopify_order_id", null: false
    t.string "order_number", null: false
    t.string "first_name"
    t.string "email"
    t.string "phone"
    t.decimal "total_price", precision: 12, scale: 2
    t.datetime "confirmed_at", null: false
    t.datetime "scheduled_at", null: false
    t.string "status", default: "pending", null: false
    t.string "error_message"
    t.string "subject_sent"
    t.text "body_sent"
    t.string "provider_message_id"
    t.datetime "sent_at"
    t.datetime "delivered_at"
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "slug"
    t.integer "link_clicks", default: 0, null: false
    t.datetime "clicked_at"
    t.string "newsletter_status"
    t.string "newsletter_error"
    t.index ["client_id", "confirmed_at"], name: "idx_order_confirmation_deliveries_client_date"
    t.index ["client_id", "status", "scheduled_at"], name: "idx_order_confirmation_deliveries_due"
    t.index ["client_id"], name: "index_order_confirmation_deliveries_on_client_id"
    t.index ["newsletter_status"], name: "idx_order_confirmation_deliveries_newsletter"
    t.index ["order_confirmation_message_id", "shopify_order_id"], name: "idx_order_confirmation_deliveries_unique", unique: true
    t.index ["order_confirmation_message_id"], name: "idx_order_confirmation_deliveries_message"
    t.index ["provider_message_id"], name: "idx_order_confirmation_deliveries_provider"
    t.index ["slug"], name: "idx_order_confirmation_deliveries_slug", unique: true
  end

  create_table "order_confirmation_messages", force: :cascade do |t|
    t.bigint "automation_id", null: false
    t.bigint "whatsapp_template_id"
    t.string "channel", default: "whatsapp", null: false
    t.integer "delay_minutes", default: 0, null: false
    t.string "subject"
    t.text "body"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["automation_id"], name: "index_order_confirmation_messages_on_automation_id"
    t.index ["whatsapp_template_id"], name: "index_order_confirmation_messages_on_whatsapp_template_id"
  end

  create_table "order_items", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "product_id"
    t.decimal "price", precision: 10, scale: 2
    t.integer "quantity"
    t.string "sku"
    t.boolean "canceled", default: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_order_items_on_order_id"
    t.index ["product_id"], name: "index_order_items_on_product_id"
  end

  create_table "orders", force: :cascade do |t|
    t.bigint "location_id"
    t.bigint "customer_id"
    t.string "shopify_order_id"
    t.string "shopify_order_number"
    t.string "kinds"
    t.text "tags"
    t.integer "staff_id"
    t.string "staff_name"
    t.datetime "shopify_creation_date"
    t.jsonb "payments", default: []
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "client_id"
    t.decimal "subtotal_price", precision: 12, scale: 2
    t.decimal "total_discounts", precision: 12, scale: 2
    t.decimal "total_price", precision: 12, scale: 2
    t.datetime "cancelled_at"
    t.decimal "total_shipping_price", precision: 12, scale: 2, default: "0.0", null: false
    t.decimal "total_tax", precision: 12, scale: 2, default: "0.0", null: false
    t.string "tracking_number"
    t.string "tracking_company"
    t.string "tracking_url"
    t.datetime "fulfilled_at"
    t.string "discount_code"
    t.bigint "landing_page_id"
    t.datetime "shopify_missing_at"
    t.index ["cancelled_at"], name: "index_orders_on_cancelled_at"
    t.index ["client_id", "shopify_order_id"], name: "index_orders_on_client_id_and_shopify_order_id", unique: true
    t.index ["client_id"], name: "index_orders_on_client_id"
    t.index ["customer_id"], name: "index_orders_on_customer_id"
    t.index ["discount_code"], name: "index_orders_on_discount_code"
    t.index ["landing_page_id"], name: "index_orders_on_landing_page_id"
    t.index ["location_id"], name: "index_orders_on_location_id"
    t.index ["shopify_order_id"], name: "index_orders_on_shopify_order_id", unique: true
    t.index ["shopify_order_number"], name: "index_orders_on_shopify_order_number"
  end

  create_table "popup_submissions", force: :cascade do |t|
    t.bigint "popup_id", null: false
    t.string "name", null: false
    t.string "email", null: false
    t.string "phone"
    t.string "shopify_customer_id"
    t.string "status", default: "success", null: false
    t.datetime "created_at", null: false
    t.index ["popup_id", "status"], name: "index_popup_submissions_on_popup_id_and_status"
    t.index ["popup_id"], name: "index_popup_submissions_on_popup_id"
  end

  create_table "popups", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.boolean "active", default: false, null: false
    t.string "title"
    t.text "description"
    t.string "coupon_code"
    t.string "button_text", default: "Cadastrar", null: false
    t.string "accent_color", default: "#7c3aed", null: false
    t.string "template", default: "template_1", null: false
    t.string "size", default: "medium", null: false
    t.integer "reappear_after_hours", default: 24, null: false
    t.string "public_token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_popups_on_client_id", unique: true
    t.index ["public_token"], name: "index_popups_on_public_token", unique: true
  end

  create_table "pre_sale_order_items", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "pre_sale_variant_id"
    t.bigint "shopify_order_id", null: false
    t.bigint "shopify_line_item_id", null: false
    t.string "order_name"
    t.bigint "shopify_customer_id"
    t.string "customer_name"
    t.string "customer_email"
    t.string "customer_phone"
    t.bigint "shopify_variant_id", null: false
    t.string "product_title"
    t.string "variant_title"
    t.integer "quantity", default: 1, null: false
    t.date "arrives_on", null: false
    t.datetime "ordered_at"
    t.datetime "cancelled_at"
    t.datetime "notified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "total_price", precision: 12, scale: 2
    t.string "currency"
    t.string "outcome"
    t.text "outcome_note"
    t.datetime "outcome_at"
    t.index ["client_id", "shopify_line_item_id"], name: "idx_pre_sale_items_line_item", unique: true
    t.index ["client_id", "shopify_order_id"], name: "idx_pre_sale_items_order"
    t.index ["client_id"], name: "index_pre_sale_order_items_on_client_id"
    t.index ["pre_sale_variant_id"], name: "index_pre_sale_order_items_on_pre_sale_variant_id"
  end

  create_table "pre_sale_variants", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "shopify_product_id", null: false
    t.bigint "shopify_variant_id", null: false
    t.string "product_title"
    t.string "variant_title"
    t.string "shopify_location_id"
    t.integer "quantity", default: 0, null: false
    t.integer "sold", default: 0, null: false
    t.date "arrives_on", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "shopify_variant_id"], name: "index_pre_sale_variants_on_client_id_and_shopify_variant_id", unique: true
    t.index ["client_id"], name: "index_pre_sale_variants_on_client_id"
  end

  create_table "products", force: :cascade do |t|
    t.string "sku"
    t.string "shopify_product_id"
    t.string "shopify_variant_id"
    t.string "shopify_inventory_item_id"
    t.string "shopify_product_name"
    t.decimal "cost", precision: 10, scale: 2
    t.decimal "price", precision: 10, scale: 2
    t.decimal "compare_at_price", precision: 10, scale: 2
    t.string "vendor"
    t.string "option1"
    t.string "option2"
    t.string "option3"
    t.text "tags"
    t.string "image_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "client_id"
    t.integer "inventory_quantity"
    t.boolean "inventory_tracked", default: true, null: false
    t.string "product_status"
    t.index ["client_id", "shopify_variant_id"], name: "index_products_on_client_and_variant", unique: true
    t.index ["client_id"], name: "index_products_on_client_id"
    t.index ["shopify_inventory_item_id"], name: "index_products_on_shopify_inventory_item_id"
    t.index ["shopify_product_id"], name: "index_products_on_shopify_product_id"
    t.index ["sku"], name: "index_products_on_sku"
  end

  create_table "profiles", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "refunds", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "order_id"
    t.string "shopify_refund_id", null: false
    t.string "shopify_order_id", null: false
    t.datetime "processed_at", null: false
    t.decimal "amount", precision: 12, scale: 2, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "processed_at"], name: "index_refunds_on_client_id_and_processed_at"
    t.index ["client_id", "shopify_refund_id"], name: "index_refunds_on_client_id_and_shopify_refund_id", unique: true
    t.index ["client_id"], name: "index_refunds_on_client_id"
    t.index ["order_id"], name: "index_refunds_on_order_id"
  end

  create_table "segment_memberships", force: :cascade do |t|
    t.bigint "segment_id", null: false
    t.bigint "customer_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["customer_id"], name: "index_segment_memberships_on_customer_id"
    t.index ["segment_id", "customer_id"], name: "index_segment_memberships_on_segment_id_and_customer_id", unique: true
    t.index ["segment_id"], name: "index_segment_memberships_on_segment_id"
  end

  create_table "segments", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "name", null: false
    t.string "description"
    t.string "kind", default: "dynamic", null: false
    t.jsonb "rules", default: {}, null: false
    t.integer "customers_count"
    t.datetime "counted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "subscribed_count"
    t.index ["client_id"], name: "index_segments_on_client_id"
  end

  create_table "shipping_quotes", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "source", null: false
    t.string "outcome", null: false
    t.string "cep"
    t.jsonb "options", default: [], null: false
    t.string "error_message"
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.index ["client_id", "created_at"], name: "index_shipping_quotes_on_client_id_and_created_at"
    t.index ["created_at"], name: "index_shipping_quotes_on_created_at"
  end

  create_table "shipping_settings", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "public_token", null: false
    t.string "checkout_token", null: false
    t.boolean "widget_active", default: false, null: false
    t.boolean "checkout_active", default: false, null: false
    t.string "carrier_service_gid"
    t.string "origin_cep"
    t.string "correios_user"
    t.text "correios_access_code"
    t.string "correios_postcard"
    t.jsonb "correios_services", default: ["03220", "03298"], null: false
    t.decimal "default_weight_kg", precision: 8, scale: 3, default: "0.3", null: false
    t.decimal "default_length_cm", precision: 8, scale: 1, default: "16.0", null: false
    t.decimal "default_width_cm", precision: 8, scale: 1, default: "11.0", null: false
    t.decimal "default_height_cm", precision: 8, scale: 1, default: "2.0", null: false
    t.string "length_metafield", default: "custom.comprimento", null: false
    t.string "width_metafield", default: "custom.largura", null: false
    t.string "height_metafield", default: "custom.altura", null: false
    t.integer "extra_days", default: 0, null: false
    t.decimal "extra_price_fixed", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "extra_price_percent", precision: 6, scale: 2, default: "0.0", null: false
    t.string "display_mode", default: "all", null: false
    t.string "delivery_format", default: "days", null: false
    t.jsonb "fixed_rates", default: [], null: false
    t.jsonb "backup_rates", default: [], null: false
    t.string "title", default: "Calcule o frete e o prazo", null: false
    t.string "button_text", default: "Calcular", null: false
    t.string "accent_color", default: "#111111", null: false
    t.boolean "show_on_product", default: true, null: false
    t.boolean "show_on_cart", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["checkout_token"], name: "index_shipping_settings_on_checkout_token", unique: true
    t.index ["client_id"], name: "index_shipping_settings_on_client_id", unique: true
    t.index ["public_token"], name: "index_shipping_settings_on_public_token", unique: true
  end

  create_table "shopify_events", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "integration_user_id", null: false
    t.string "kind"
    t.string "session_id"
    t.string "shopify_event_id"
    t.jsonb "payload", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "event_id"
    t.string "event_name"
    t.string "event_type"
    t.string "shop_domain"
    t.datetime "event_timestamp"
    t.jsonb "data"
    t.jsonb "context"
    t.jsonb "raw_payload"
    t.index ["client_id", "created_at"], name: "index_shopify_events_on_client_id_and_created_at"
    t.index ["client_id", "kind"], name: "index_shopify_events_on_client_id_and_kind"
    t.index ["client_id"], name: "index_shopify_events_on_client_id"
    t.index ["event_name"], name: "index_shopify_events_on_event_name"
    t.index ["event_timestamp"], name: "index_shopify_events_on_event_timestamp"
    t.index ["integration_user_id"], name: "index_shopify_events_on_integration_user_id"
    t.index ["kind"], name: "index_shopify_events_on_kind"
    t.index ["session_id", "event_name"], name: "index_shopify_events_on_session_id_and_event_name"
    t.index ["session_id"], name: "index_shopify_events_on_session_id"
    t.index ["shop_domain", "kind"], name: "index_shopify_events_on_shop_domain_and_kind"
    t.index ["shop_domain"], name: "index_shopify_events_on_shop_domain"
    t.index ["shopify_event_id"], name: "index_shopify_events_on_shopify_event_id"
  end

  create_table "shopify_proxy_calls", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "integration_user_id"
    t.string "operation", null: false
    t.string "status", null: false
    t.jsonb "summary", default: {}, null: false
    t.text "error_message"
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "created_at"], name: "index_shopify_proxy_calls_on_client_id_and_created_at"
    t.index ["client_id"], name: "index_shopify_proxy_calls_on_client_id"
    t.index ["integration_user_id"], name: "index_shopify_proxy_calls_on_integration_user_id"
  end

  create_table "size_chart_events", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "size_chart_id"
    t.string "kind", null: false
    t.string "product_handle"
    t.string "size"
    t.jsonb "inputs", default: {}, null: false
    t.datetime "created_at", null: false
    t.string "shopify_product_id"
    t.string "recommended_size"
    t.integer "quantity"
    t.bigint "order_id"
    t.index ["client_id", "kind", "created_at"], name: "index_size_chart_events_on_client_id_and_kind_and_created_at"
    t.index ["client_id"], name: "index_size_chart_events_on_client_id"
    t.index ["order_id", "shopify_product_id", "size"], name: "index_size_chart_events_on_order_product_size", unique: true, where: "(order_id IS NOT NULL)"
    t.index ["size_chart_id"], name: "index_size_chart_events_on_size_chart_id"
  end

  create_table "size_chart_settings", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "public_token", null: false
    t.boolean "active", default: false, null: false
    t.string "link_text", default: "Descubra seu tamanho", null: false
    t.string "accent_color", default: "#111111", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_size_chart_settings_on_client_id", unique: true
    t.index ["public_token"], name: "index_size_chart_settings_on_public_token", unique: true
  end

  create_table "size_charts", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "name", null: false
    t.string "gender", default: "feminino", null: false
    t.jsonb "measures", default: [], null: false
    t.jsonb "rows", default: [], null: false
    t.jsonb "product_types", default: [], null: false
    t.jsonb "product_tags", default: [], null: false
    t.jsonb "product_ids", default: [], null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_size_charts_on_client_id"
  end

  create_table "tiny_accounts", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "name", null: false
    t.string "cnpj", null: false
    t.text "api_token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "app_client_id"
    t.text "app_client_secret"
    t.text "access_token"
    t.text "refresh_token"
    t.datetime "access_token_expires_at"
    t.datetime "connected_at"
    t.string "connection_error"
    t.index ["client_id", "cnpj"], name: "index_tiny_accounts_on_client_id_and_cnpj", unique: true
    t.index ["client_id"], name: "index_tiny_accounts_on_client_id"
  end

  create_table "tiny_branch_orders", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "source_account_id", null: false
    t.bigint "tiny_account_id", null: false
    t.string "sales_order_id", null: false
    t.string "sales_order_number"
    t.date "order_date"
    t.string "sales_status"
    t.decimal "total", precision: 12, scale: 2
    t.jsonb "items", default: [], null: false
    t.string "status", default: "waiting", null: false
    t.datetime "step_started_at"
    t.string "purchase_order_id"
    t.string "purchase_order_number"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_tiny_branch_orders_on_client_id"
    t.index ["source_account_id", "sales_order_id"], name: "idx_on_source_account_id_sales_order_id_ebe35fb297", unique: true
    t.index ["source_account_id"], name: "index_tiny_branch_orders_on_source_account_id"
    t.index ["tiny_account_id"], name: "index_tiny_branch_orders_on_tiny_account_id"
  end

  create_table "tiny_entry_notes", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "source_account_id", null: false
    t.string "source_note_id", null: false
    t.bigint "tiny_account_id", null: false
    t.string "access_key", null: false
    t.string "number"
    t.string "series"
    t.string "natureza"
    t.datetime "issued_at"
    t.decimal "total", precision: 12, scale: 2
    t.text "xml", null: false
    t.jsonb "items", default: [], null: false
    t.string "status", default: "pending", null: false
    t.datetime "step_started_at"
    t.string "in_note_id"
    t.datetime "stock_posted_at"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_tiny_entry_notes_on_client_id"
    t.index ["source_account_id", "source_note_id"], name: "index_tiny_entry_notes_on_source_account_id_and_source_note_id", unique: true
    t.index ["source_account_id"], name: "index_tiny_entry_notes_on_source_account_id"
    t.index ["tiny_account_id", "access_key"], name: "index_tiny_entry_notes_on_tiny_account_id_and_access_key", unique: true
    t.index ["tiny_account_id"], name: "index_tiny_entry_notes_on_tiny_account_id"
  end

  create_table "tiny_store_orders", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "source_order_id", null: false
    t.string "source_order_number"
    t.string "shopify_order_id", null: false
    t.string "shopify_order_name"
    t.date "order_date"
    t.string "customer_name"
    t.decimal "total", precision: 12, scale: 2
    t.jsonb "items", default: [], null: false
    t.string "status", default: "waiting", null: false
    t.boolean "review", default: false, null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "step_started_at"
    t.string "target_order_id"
    t.string "target_order_number"
    t.string "note_id"
    t.string "note_number"
    t.string "access_key"
    t.datetime "source_cancelled_at"
    t.datetime "stock_posted_at"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "shopify_order_id"], name: "index_tiny_store_orders_on_client_id_and_shopify_order_id", unique: true
    t.index ["client_id"], name: "index_tiny_store_orders_on_client_id"
  end

  create_table "tiny_transfers", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "tiny_order_id", null: false
    t.string "order_number"
    t.date "order_date", null: false
    t.string "supplier"
    t.decimal "order_total", precision: 12, scale: 2
    t.string "status", default: "pending", null: false
    t.datetime "step_started_at"
    t.jsonb "items", default: [], null: false
    t.decimal "note_total", precision: 12, scale: 2
    t.string "out_note_id"
    t.string "out_note_number"
    t.datetime "emitted_at"
    t.string "in_note_id"
    t.datetime "stock_posted_at"
    t.jsonb "stock_before", default: {}, null: false
    t.jsonb "stock_after", default: {}, null: false
    t.datetime "stock_checked_at"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "lines", default: [], null: false
    t.index ["client_id", "tiny_order_id"], name: "index_tiny_transfers_on_client_id_and_tiny_order_id", unique: true
    t.index ["client_id"], name: "index_tiny_transfers_on_client_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "name"
    t.string "phone"
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "current_sign_in_at"
    t.datetime "last_sign_in_at"
    t.string "current_sign_in_ip"
    t.string "last_sign_in_ip"
    t.string "confirmation_token"
    t.string "unlock_token"
    t.datetime "confirmed_at"
    t.datetime "confirmation_sent_at"
    t.string "unconfirmed_email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "profile_id"
    t.bigint "client_id"
    t.string "utm_code"
    t.string "discount_code"
    t.string "login_code_digest"
    t.datetime "login_code_sent_at"
    t.integer "login_code_attempts", default: 0, null: false
    t.integer "login_code_sends", default: 0, null: false
    t.datetime "login_code_window_started_at"
    t.boolean "two_step_exempt", default: false, null: false
    t.index ["client_id"], name: "index_users_on_client_id"
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["discount_code"], name: "index_users_on_discount_code"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["profile_id"], name: "index_users_on_profile_id"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["unlock_token"], name: "index_users_on_unlock_token", unique: true
    t.index ["utm_code"], name: "index_users_on_utm_code", unique: true
  end

  create_table "whatsapp_chat_messages", force: :cascade do |t|
    t.bigint "whatsapp_chat_id", null: false
    t.bigint "user_id"
    t.string "direction", null: false
    t.string "kind", default: "text", null: false
    t.text "body"
    t.boolean "note", default: false, null: false
    t.string "source"
    t.string "source_label"
    t.string "media_id"
    t.string "media_mime"
    t.string "media_filename"
    t.string "wamid"
    t.string "reply_to_wamid"
    t.string "status"
    t.string "error"
    t.datetime "sent_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_whatsapp_chat_messages_on_user_id"
    t.index ["wamid"], name: "index_whatsapp_chat_messages_on_wamid", unique: true
    t.index ["whatsapp_chat_id", "sent_at"], name: "index_whatsapp_chat_messages_on_whatsapp_chat_id_and_sent_at"
    t.index ["whatsapp_chat_id"], name: "index_whatsapp_chat_messages_on_whatsapp_chat_id"
  end

  create_table "whatsapp_chats", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "customer_id"
    t.bigint "assigned_user_id"
    t.string "phone", null: false
    t.string "contact_name"
    t.string "status", default: "open", null: false
    t.jsonb "tags", default: [], null: false
    t.integer "unread_count", default: 0, null: false
    t.string "last_message_preview"
    t.datetime "last_message_at"
    t.datetime "last_inbound_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assigned_user_id"], name: "index_whatsapp_chats_on_assigned_user_id"
    t.index ["client_id", "phone"], name: "index_whatsapp_chats_on_client_id_and_phone", unique: true
    t.index ["client_id", "status", "last_message_at"], name: "idx_on_client_id_status_last_message_at_d9d875c4e2"
    t.index ["client_id"], name: "index_whatsapp_chats_on_client_id"
    t.index ["customer_id"], name: "index_whatsapp_chats_on_customer_id"
  end

  create_table "whatsapp_quick_replies", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "shortcut", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id", "shortcut"], name: "index_whatsapp_quick_replies_on_client_id_and_shortcut", unique: true
    t.index ["client_id"], name: "index_whatsapp_quick_replies_on_client_id"
  end

  create_table "whatsapp_templates", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "name", null: false
    t.string "label", null: false
    t.string "category", default: "MARKETING", null: false
    t.string "language", default: "pt_BR", null: false
    t.text "body", null: false
    t.string "body_example"
    t.string "footer"
    t.string "button_text"
    t.string "button_url"
    t.string "meta_id"
    t.string "status", default: "draft", null: false
    t.string "rejection_reason"
    t.datetime "synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "header_text"
    t.boolean "imported", default: false, null: false
    t.string "unsupported_reason"
    t.integer "stats_sent", default: 0, null: false
    t.integer "stats_delivered", default: 0, null: false
    t.integer "stats_read", default: 0, null: false
    t.integer "stats_clicked", default: 0, null: false
    t.datetime "stats_synced_at"
    t.integer "url_button_index"
    t.integer "copy_code_button_index"
    t.index ["client_id", "name"], name: "index_whatsapp_templates_on_client_id_and_name", unique: true
    t.index ["client_id", "status"], name: "index_whatsapp_templates_on_client_id_and_status"
    t.index ["client_id"], name: "index_whatsapp_templates_on_client_id"
  end

  create_table "wishlist_events", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.string "shopify_product_id", null: false
    t.string "kind", null: false
    t.string "visitor_id"
    t.bigint "shopify_customer_id"
    t.datetime "created_at", null: false
    t.index ["client_id", "created_at"], name: "index_wishlist_events_on_client_id_and_created_at"
    t.index ["client_id", "shopify_product_id"], name: "index_wishlist_events_on_client_id_and_shopify_product_id"
  end

  add_foreign_key "abandoned_checkouts", "clients"
  add_foreign_key "abandoned_checkouts", "customers"
  add_foreign_key "abandoned_checkouts", "whatsapp_templates", on_delete: :nullify
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ad_cost_snapshots", "clients"
  add_foreign_key "ad_costs", "clients"
  add_foreign_key "automation_actions", "automations"
  add_foreign_key "automation_actions", "customers"
  add_foreign_key "automation_actions", "orders"
  add_foreign_key "automations", "clients"
  add_foreign_key "automations", "whatsapp_templates", on_delete: :nullify
  add_foreign_key "back_in_stock_alerts", "clients"
  add_foreign_key "back_in_stock_settings", "clients"
  add_foreign_key "back_in_stock_settings", "email_templates", on_delete: :nullify
  add_foreign_key "billing_charges", "clients"
  add_foreign_key "busca_frete_custom_plans", "busca_frete_clients", column: "client_id", on_delete: :cascade
  add_foreign_key "busca_frete_provider_credentials", "busca_frete_clients", column: "client_id", on_delete: :cascade
  add_foreign_key "busca_frete_quote_attempt_providers", "busca_frete_quote_attempts", column: "quote_attempt_id", on_delete: :cascade
  add_foreign_key "busca_frete_quote_attempts", "busca_frete_clients", column: "client_id", on_delete: :cascade
  add_foreign_key "busca_frete_settings", "busca_frete_clients", column: "client_id", on_delete: :cascade
  add_foreign_key "campaign_messages", "campaigns", on_delete: :cascade
  add_foreign_key "campaign_messages", "email_templates", on_delete: :nullify
  add_foreign_key "campaign_messages", "whatsapp_templates", on_delete: :nullify
  add_foreign_key "campaign_recipients", "campaign_messages", on_delete: :cascade
  add_foreign_key "campaign_recipients", "campaigns", on_delete: :cascade
  add_foreign_key "campaign_recipients", "customers", on_delete: :nullify
  add_foreign_key "campaign_segments", "campaigns", on_delete: :cascade
  add_foreign_key "campaign_segments", "segments", on_delete: :cascade
  add_foreign_key "campaigns", "clients"
  add_foreign_key "campaigns", "email_templates", on_delete: :nullify
  add_foreign_key "campaigns", "segments", on_delete: :nullify
  add_foreign_key "campaigns", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "campaigns", "users", column: "published_by_id", on_delete: :nullify
  add_foreign_key "conversion_insights", "clients"
  add_foreign_key "custom_automation_runs", "clients"
  add_foreign_key "custom_automation_runs", "users"
  add_foreign_key "custom_automation_settings", "clients"
  add_foreign_key "customer_profiles", "clients"
  add_foreign_key "customer_profiles", "customers"
  add_foreign_key "customer_wishlists", "clients"
  add_foreign_key "customers", "clients"
  add_foreign_key "email_events", "back_in_stock_alerts", on_delete: :cascade
  add_foreign_key "email_events", "campaign_recipients", on_delete: :cascade
  add_foreign_key "email_events", "campaigns", on_delete: :cascade
  add_foreign_key "email_events", "clients"
  add_foreign_key "email_events", "flow_deliveries", on_delete: :nullify
  add_foreign_key "email_events", "order_confirmation_deliveries", on_delete: :nullify
  add_foreign_key "email_suppressions", "clients"
  add_foreign_key "email_suppressions", "email_templates", on_delete: :nullify
  add_foreign_key "email_templates", "clients"
  add_foreign_key "flow_deliveries", "clients"
  add_foreign_key "flow_deliveries", "flow_runs", on_delete: :cascade
  add_foreign_key "flow_deliveries", "flows"
  add_foreign_key "flow_runs", "abandoned_checkouts", on_delete: :nullify
  add_foreign_key "flow_runs", "clients"
  add_foreign_key "flow_runs", "customer_profiles", on_delete: :nullify
  add_foreign_key "flow_runs", "flows"
  add_foreign_key "flow_segment_members", "flows", on_delete: :cascade
  add_foreign_key "flows", "clients"
  add_foreign_key "goals", "clients"
  add_foreign_key "integration_users", "clients"
  add_foreign_key "landing_page_leads", "landing_pages"
  add_foreign_key "landing_pages", "clients"
  add_foreign_key "locations", "clients"
  add_foreign_key "message_usages", "clients"
  add_foreign_key "order_confirmation_deliveries", "clients", on_delete: :cascade
  add_foreign_key "order_confirmation_deliveries", "order_confirmation_messages", on_delete: :nullify
  add_foreign_key "order_confirmation_messages", "automations", on_delete: :cascade
  add_foreign_key "order_confirmation_messages", "whatsapp_templates", on_delete: :nullify
  add_foreign_key "order_items", "orders"
  add_foreign_key "order_items", "products"
  add_foreign_key "orders", "clients"
  add_foreign_key "orders", "customers"
  add_foreign_key "orders", "landing_pages", on_delete: :nullify
  add_foreign_key "orders", "locations"
  add_foreign_key "popup_submissions", "popups"
  add_foreign_key "popups", "clients"
  add_foreign_key "pre_sale_order_items", "clients"
  add_foreign_key "pre_sale_order_items", "pre_sale_variants"
  add_foreign_key "pre_sale_variants", "clients"
  add_foreign_key "products", "clients"
  add_foreign_key "refunds", "clients"
  add_foreign_key "refunds", "orders"
  add_foreign_key "segment_memberships", "customers"
  add_foreign_key "segment_memberships", "segments", on_delete: :cascade
  add_foreign_key "segments", "clients"
  add_foreign_key "shipping_quotes", "clients", on_delete: :cascade
  add_foreign_key "shipping_settings", "clients", on_delete: :cascade
  add_foreign_key "shopify_events", "clients"
  add_foreign_key "shopify_events", "integration_users"
  add_foreign_key "shopify_proxy_calls", "clients"
  add_foreign_key "shopify_proxy_calls", "integration_users"
  add_foreign_key "size_chart_events", "clients"
  add_foreign_key "size_chart_events", "orders", on_delete: :cascade
  add_foreign_key "size_chart_events", "size_charts", on_delete: :nullify
  add_foreign_key "size_chart_settings", "clients"
  add_foreign_key "size_charts", "clients"
  add_foreign_key "tiny_accounts", "clients"
  add_foreign_key "tiny_branch_orders", "clients"
  add_foreign_key "tiny_branch_orders", "tiny_accounts"
  add_foreign_key "tiny_branch_orders", "tiny_accounts", column: "source_account_id"
  add_foreign_key "tiny_entry_notes", "clients"
  add_foreign_key "tiny_entry_notes", "tiny_accounts"
  add_foreign_key "tiny_entry_notes", "tiny_accounts", column: "source_account_id"
  add_foreign_key "tiny_store_orders", "clients"
  add_foreign_key "tiny_transfers", "clients"
  add_foreign_key "users", "clients"
  add_foreign_key "users", "profiles"
  add_foreign_key "whatsapp_chat_messages", "users", on_delete: :nullify
  add_foreign_key "whatsapp_chat_messages", "whatsapp_chats", on_delete: :cascade
  add_foreign_key "whatsapp_chats", "clients"
  add_foreign_key "whatsapp_chats", "customers", on_delete: :nullify
  add_foreign_key "whatsapp_chats", "users", column: "assigned_user_id", on_delete: :nullify
  add_foreign_key "whatsapp_quick_replies", "clients"
  add_foreign_key "whatsapp_templates", "clients"
  add_foreign_key "wishlist_events", "clients"
end
