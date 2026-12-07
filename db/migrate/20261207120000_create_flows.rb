class CreateFlows < ActiveRecord::Migration[7.2]
  def change
    create_table :flows do |t|
      t.references :client, null: false, foreign_key: true
      t.string :name, null: false
      t.string :status, null: false, default: 'draft'
      t.string :trigger_type, null: false
      t.jsonb :trigger_config, null: false, default: {}
      t.boolean :exit_on_purchase, null: false, default: true
      t.jsonb :definition, null: false, default: {}
      t.string :test_email
      t.string :test_phone
      t.datetime :activated_at
      t.datetime :enrolled_until
      t.timestamps
    end
    add_index :flows, %i[client_id status]

    create_table :flow_runs do |t|
      t.references :flow, null: false, foreign_key: true
      t.references :client, null: false, foreign_key: true
      t.references :customer_profile, foreign_key: { on_delete: :nullify }
      t.references :abandoned_checkout, foreign_key: { on_delete: :nullify }
      t.string :email
      t.string :phone
      t.string :name
      t.string :current_step_id
      t.datetime :next_run_at
      t.string :status, null: false, default: 'active'
      t.string :exit_reason
      t.datetime :entered_at, null: false
      t.datetime :finished_at
      t.jsonb :path, null: false, default: []
      t.timestamps
    end
    add_index :flow_runs, %i[status next_run_at]
    add_index :flow_runs, %i[flow_id customer_profile_id], unique: true, where: "status = 'active'",
                                                            name: 'index_flow_runs_active_profile'
    add_index :flow_runs, %i[flow_id abandoned_checkout_id], unique: true, where: "status = 'active'",
                                                              name: 'index_flow_runs_active_checkout'

    create_table :flow_deliveries do |t|
      t.references :flow_run, null: false, foreign_key: { on_delete: :cascade }
      t.references :flow, null: false, foreign_key: true
      t.references :client, null: false, foreign_key: true
      t.string :step_id, null: false
      t.string :channel, null: false
      t.string :status, null: false
      t.string :email
      t.string :phone
      t.string :provider_message_id
      t.text :error
      t.datetime :sent_at
      t.timestamps
    end
    add_index :flow_deliveries, %i[flow_run_id step_id], unique: true
    add_index :flow_deliveries, %i[flow_id step_id status]
    add_index :flow_deliveries, %i[client_id channel sent_at]

    create_table :flow_segment_members do |t|
      t.references :flow, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.bigint :customer_profile_id, null: false
      t.timestamps
    end
    add_index :flow_segment_members, %i[flow_id customer_profile_id], unique: true

    add_reference :email_events, :flow_delivery, foreign_key: { on_delete: :nullify }
  end
end
