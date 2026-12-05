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
      # 数千件のアクティビティを持つグループでも読み込む件数がグループの数で収まるよう、
      # 各グループの最新のアクティビティだけを読み込む。
      activities = activities
        .select("DISTINCT ON (activities.activity_group_id) activities.*")
        .order(:activity_group_id, created_at: :desc, id: :desc)
    end
    activities = activities.to_a

    trackable_ids_by_type = activities
      .group_by { |activity| activity.trackable_type.to_s }
      .transform_values { |grouped_activities| grouped_activities.map(&:trackable_id) }
    statuses_by_id = Status
      .eager_load(work: :work_image)
      .where(id: trackable_ids_by_type.fetch("Status", []))
      .index_by(&:id)
    episode_records_by_id = EpisodeRecord.where(id: trackable_ids_by_type.fetch("EpisodeRecord", [])).index_by(&:id)
    work_records_by_id = WorkRecord.where(id: trackable_ids_by_type.fetch("WorkRecord", [])).index_by(&:id)
    records_by_id = Record
      .preload(:user, :work_record, work: :work_image, episode_record: [:episode])
      .where(id: episode_records_by_id.values.map(&:record_id) + work_records_by_id.values.map(&:record_id))
      .index_by(&:id)

    activities_by_activity_group_id = activities.group_by(&:activity_group_id)

    activity_groups.index_with do |activity_group|
      items = activities_by_activity_group_id.fetch(activity_group.id, []).filter_map do |activity|
        case activity.trackable_type.to_s
        when "Status"
          statuses_by_id[activity.trackable_id]
        when "EpisodeRecord"
          records_by_id[episode_records_by_id[activity.trackable_id]&.record_id]
        when "WorkRecord"
          records_by_id[work_records_by_id[activity.trackable_id]&.record_id]
        end
      end
      items = items.sort_by { |item| [item.created_at, item.id] }.reverse

      case limit
      when :first
        items.first
      else
        items
      end
    end
  end
end
