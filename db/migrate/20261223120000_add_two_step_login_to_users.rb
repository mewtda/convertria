# Login em 2 etapas: código de uso único enviado por e-mail (guardado só como hash).
class AddTwoStepLoginToUsers < ActiveRecord::Migration[7.2]
  def change
    change_table :users, bulk: true do |t|
      t.string :login_code_digest
      t.datetime :login_code_sent_at
      t.integer :login_code_attempts, default: 0, null: false
      t.integer :login_code_sends, default: 0, null: false
      t.datetime :login_code_window_started_at
      t.boolean :two_step_exempt, default: false, null: false
    end
  end
end
