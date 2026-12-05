# typed: false
# frozen_string_literal: true

class ActivityGroup < ApplicationRecord
  extend Enumerize

  include BatchDestroyable

  ITEMABLE_TYPES = %w[
    AnimeRecord
    Status
    EpisodeRecord
    WorkRecord
  ].freeze

  enumerize :itemable_type, in: ITEMABLE_TYPES, scope: true

  belongs_to :user
  has_many :activities, dependent: :destroy
  has_many :ordered_activities, -> { order(created_at: :desc) }, class_name: "Activity"

  define_prelude(:first_item) do |activity_groups|
    load_items(activity_groups, :first)
  end

  define_prelude(:items) do |activity_groups|
    load_items(activity_groups, :all)
  end

  def self.load_items(activity_groups, limit)
    activities = Activity.where(activity_group_id: activity_groups.map(&:id))
    if limit == :first
      # 表示できる項目の作成順を保ちつつ、グループごとに1件だけを読み込む。
      activities = activities
        .joins(<<~SQL)
          LEFT JOIN statuses ON activities.trackable_type = 'Status' AND statuses.id = activities.trackable_id
          LEFT JOIN episode_records ON activities.trackable_type = 'EpisodeRecord' AND episode_records.id = activities.trackable_id
          LEFT JOIN work_records ON activities.trackable_type = 'WorkRecord' AND work_records.id = activities.trackable_id
          LEFT JOIN records ON records.id = COALESCE(episode_records.record_id, work_records.record_id)
        SQL
        .where("statuses.id IS NOT NULL OR records.id IS NOT NULL")
        .select("DISTINCT ON (activities.activity_group_id) activities.*")
        .order(:activity_group_id)
        # statuses.created_atはtimestamptz、records.created_atはUTCで保存したtimestampのため、型をそろえて比べる。
        .order(Arel.sql(<<~SQL.squish))
          COALESCE(statuses.created_at, records.created_at AT TIME ZONE 'UTC') DESC,
          COALESCE(statuses.id, records.id) DESC,
          activities.id DESC
        SQL
    end
    activities = activities.to_a

    trackable_ids_by_type = activities
      .group_by { |activity| activity.trackable_type.to_s }
      .transform_values { |grouped_activities| grouped_activities.map(&:trackable_id) }
    statuses_by_id = Status
      .eager_load(work: :work_image)
      .where(id: trackable_ids_by_type.fetch("Status", []))
      .index_by(&:id)
    record_ids_by_episode_record_id = EpisodeRecord.where(id: trackable_ids_by_type.fetch("EpisodeRecord", [])).pluck(:id, :record_id).to_h
    record_ids_by_work_record_id = WorkRecord.where(id: trackable_ids_by_type.fetch("WorkRecord", [])).pluck(:id, :record_id).to_h
    records_by_id = Record
      .preload(:user, :work_record, work: :work_image, episode_record: [:episode])
      .where(id: record_ids_by_episode_record_id.values + record_ids_by_work_record_id.values)
      .index_by(&:id)

    activities_by_activity_group_id = activities.group_by(&:activity_group_id)

    activity_groups.index_with do |activity_group|
      items = activities_by_activity_group_id.fetch(activity_group.id, []).filter_map do |activity|
        case activity.trackable_type.to_s
        when "Status"
          statuses_by_id[activity.trackable_id]
        when "EpisodeRecord"
          records_by_id[record_ids_by_episode_record_id[activity.trackable_id]]
        when "WorkRecord"
          records_by_id[record_ids_by_work_record_id[activity.trackable_id]]
        end
      end

      case limit
      when :first
        items.first
      else
        # PostgreSQLの降順と同じく、作成日時が無いステータスを先に置く。
        items.uniq.sort_by { |item| [item.created_at.nil? ? 1 : 0, item.created_at, item.id] }.reverse
      end
    end
  end
end
