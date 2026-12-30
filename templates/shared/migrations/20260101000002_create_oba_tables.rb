# Tables that oba uses for jobs, cache, rate limits and live updates.
create_table :oba_jobs do |t|
  t.string :job, null: false
  t.text :args, null: false
  t.datetime :run_at, null: false
  t.integer :attempts, null: false, default: 0
  t.datetime :locked_at
  t.string :locked_by
  t.datetime :failed_at
  t.text :error
  t.datetime :created_at, null: false
  t.index [:failed_at, :run_at]
end

create_table :oba_schedules, primary_key: :name, id: :string do |t|
  t.string :time, null: false
  t.datetime :next_run_at, null: false
end

create_table :oba_limits, primary_key: :key, id: :string do |t|
  t.integer :count, null: false
  t.bigint :resets_at, null: false
end

create_table :oba_cache, primary_key: :key, id: :string do |t|
  t.text :value, null: false
  t.datetime :expires_at, null: false
end

create_table :oba_live do |t|
  t.string :channel, null: false
  t.text :data, null: false
  t.datetime :created_at, null: false
end
