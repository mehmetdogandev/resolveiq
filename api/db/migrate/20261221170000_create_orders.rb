class CreateOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :orders do |t|
      t.string :number, null: false
      t.references :customer, null: false, foreign_key: { on_delete: :cascade }
      t.string :product
      t.integer :quantity, null: false, default: 1
      t.decimal :total, precision: 10, scale: 2, null: false, default: 0
      t.string :status, null: false, default: "preparing"
      t.datetime :ordered_at, null: false
      t.datetime :shipped_at
      t.datetime :delivered_at
      t.string :carrier
      t.string :tracking_number
      t.string :invoice_number
      t.timestamps
    end
    add_index :orders, :number, unique: true
    add_index :orders, %i[customer_id ordered_at]
  end
end
