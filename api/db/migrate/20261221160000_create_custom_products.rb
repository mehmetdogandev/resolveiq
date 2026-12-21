class CreateCustomProducts < ActiveRecord::Migration[8.1]
  def change
    create_table :custom_products do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end
    add_index :custom_products, :code, unique: true
  end
end
