class AddEmailReplyToToClients < ActiveRecord::Migration[7.2]
  def change
    add_column :clients, :email_reply_to, :string
  end
end
