class AddDurationMsToRuns < ActiveRecord::Migration[7.1]
  def change
    add_column :runs, :duration_ms, :integer
    add_column :runs, :flags, :string
  end
end
