# typed: false
# frozen_string_literal: true

describe ActivityGroup, type: :model do
  describe ".load_items" do
    it "アクティビティの作成順が異なっても、:firstは最新のステータスを返すこと" do
      user = FactoryBot.create(:registered_user)
      activity_group = FactoryBot.create(:activity_group, user:, itemable_type: "Status")
      old_status = FactoryBot.create(:status, user:, created_at: 2.hours.ago)
      new_status = FactoryBot.create(:status, user:, created_at: 1.hour.ago)
      FactoryBot.create(:activity, user:, activity_group:, itemable: new_status, created_at: 45.minutes.ago)
      FactoryBot.create(:activity, user:, activity_group:, itemable: old_status, created_at: 30.minutes.ago)

      result = ActivityGroup.load_items([activity_group], :first)

      expect(result[activity_group]).to eq(new_status)
    end

    it "エピソードの記録の作成順が異なっても、:firstは親の記録が最新のものを返すこと" do
      user = FactoryBot.create(:registered_user)
      activity_group = FactoryBot.create(:activity_group, user:, itemable_type: "EpisodeRecord")
      old_episode_record = create_episode_record(user:, created_at: 40.minutes.ago, record_created_at: 2.hours.ago)
      new_episode_record = create_episode_record(user:, created_at: 50.minutes.ago, record_created_at: 1.hour.ago)
      FactoryBot.create(:activity, user:, activity_group:, itemable: new_episode_record, created_at: 30.minutes.ago)
      FactoryBot.create(:activity, user:, activity_group:, itemable: old_episode_record, created_at: 20.minutes.ago)

      result = ActivityGroup.load_items([activity_group], :first)

      expect(result[activity_group]).to eq(new_episode_record.record)
    end

    it "作品の記録のグループのとき、:firstは最新の記録を返すこと" do
      user = FactoryBot.create(:registered_user)
      activity_group = FactoryBot.create(:activity_group, user:, itemable_type: "WorkRecord")
      old_work_record = create_work_record(user:, created_at: 2.hours.ago)
      new_work_record = create_work_record(user:, created_at: 1.hour.ago)
      FactoryBot.create(:activity, user:, activity_group:, itemable: old_work_record, created_at: 2.hours.ago)
      FactoryBot.create(:activity, user:, activity_group:, itemable: new_work_record, created_at: 1.hour.ago)

      result = ActivityGroup.load_items([activity_group], :first)

      expect(result[activity_group]).to eq(new_work_record.record)
    end

    it "最新のアクティビティの参照先が無いとき、:firstは表示できる最新の項目を返すこと" do
      user = FactoryBot.create(:registered_user)
      activity_group = FactoryBot.create(:activity_group, user:, itemable_type: "Status")
      old_status = FactoryBot.create(:status, user:, created_at: 2.hours.ago)
      new_status = FactoryBot.create(:status, user:, created_at: 1.hour.ago)
      FactoryBot.create(:activity, user:, activity_group:, itemable: old_status, created_at: 2.hours.ago)
      FactoryBot.create(:activity, user:, activity_group:, itemable: new_status, created_at: 1.hour.ago)
      new_status.delete

      result = ActivityGroup.load_items([activity_group], :first)

      expect(result[activity_group]).to eq(old_status)
    end

    it "複数のグループを読み込むとき、:firstは各グループの最新の1件に絞ること" do
      user = FactoryBot.create(:registered_user)
      status_activity_group = FactoryBot.create(:activity_group, user:, itemable_type: "Status")
      old_status = FactoryBot.create(:status, user:, created_at: 4.hours.ago)
      new_status = FactoryBot.create(:status, user:, created_at: 3.hours.ago)
      FactoryBot.create(:activity, user:, activity_group: status_activity_group, itemable: old_status, created_at: 4.hours.ago)
      FactoryBot.create(:activity, user:, activity_group: status_activity_group, itemable: new_status, created_at: 3.hours.ago)
      record_activity_group = FactoryBot.create(:activity_group, user:, itemable_type: "EpisodeRecord")
      old_episode_record = create_episode_record(user:, created_at: 2.hours.ago)
      new_episode_record = create_episode_record(user:, created_at: 1.hour.ago)
      FactoryBot.create(:activity, user:, activity_group: record_activity_group, itemable: old_episode_record, created_at: 2.hours.ago)
      FactoryBot.create(:activity, user:, activity_group: record_activity_group, itemable: new_episode_record, created_at: 1.hour.ago)

      loaded_counts = Hash.new(0)
      count_loaded_records = ->(event) { loaded_counts[event.payload[:class_name]] += event.payload[:record_count] }
      result = ActiveSupport::Notifications.subscribed(count_loaded_records, "instantiation.active_record") do
        ActivityGroup.load_items([status_activity_group, record_activity_group], :first)
      end

      expect(result[status_activity_group]).to eq(new_status)
      expect(result[record_activity_group]).to eq(new_episode_record.record)
      expect(loaded_counts).to include("Activity" => 2, "Status" => 1, "Record" => 1)
    end

    it ":allは、グループの全件を重複なく新しい順に返すこと" do
      user = FactoryBot.create(:registered_user)
      activity_group = FactoryBot.create(:activity_group, user:, itemable_type: "EpisodeRecord")
      episode_records = [3, 1, 2].map do |hours|
        episode_record = create_episode_record(user:, created_at: hours.hours.ago)
        FactoryBot.create(:activity, user:, activity_group:, itemable: episode_record, created_at: hours.hours.ago)
        episode_record
      end
      FactoryBot.create(:activity, user:, activity_group:, itemable: episode_records.first)
      other_activity_group = FactoryBot.create(:activity_group, user:, itemable_type: "EpisodeRecord")
      other_episode_record = create_episode_record(user:, created_at: 30.minutes.ago)
      FactoryBot.create(:activity, user:, activity_group: other_activity_group, itemable: other_episode_record, created_at: 30.minutes.ago)

      result = ActivityGroup.load_items([activity_group, other_activity_group], :all)

      expect(result[activity_group]).to eq([episode_records[1].record, episode_records[2].record, episode_records[0].record])
      expect(result[other_activity_group]).to eq([other_episode_record.record])
    end

    it "作成日時が無いステータスがあるとき、:firstと:allはその項目を先頭に置くこと" do
      user = FactoryBot.create(:registered_user)
      activity_group = FactoryBot.create(:activity_group, user:, itemable_type: "Status")
      status = FactoryBot.create(:status, user:)
      undated_status = FactoryBot.create(:status, user:)
      undated_status.update_column(:created_at, nil)
      FactoryBot.create(:activity, user:, activity_group:, itemable: undated_status, created_at: 2.hours.ago)
      FactoryBot.create(:activity, user:, activity_group:, itemable: status, created_at: 1.hour.ago)

      expect(ActivityGroup.load_items([activity_group], :first)[activity_group]).to eq(undated_status)
      expect(ActivityGroup.load_items([activity_group], :all)[activity_group]).to eq([undated_status, status])
    end

    it "アクティビティが無いグループのとき、:firstはnilを、:allは空の配列を返すこと" do
      user = FactoryBot.create(:registered_user)
      activity_group = FactoryBot.create(:activity_group, user:, itemable_type: "Status")

      expect(ActivityGroup.load_items([activity_group], :first)[activity_group]).to be_nil
      expect(ActivityGroup.load_items([activity_group], :all)[activity_group]).to eq([])
    end
  end

  def create_episode_record(user:, created_at:, record_created_at: created_at)
    record = FactoryBot.create(:record, user:, created_at: record_created_at)
    FactoryBot.create(:episode_record, user:, record:, work: record.work, created_at:)
  end

  def create_work_record(user:, created_at:)
    record = FactoryBot.create(:record, user:, created_at:)
    FactoryBot.create(:work_record, user:, record:, work: record.work, created_at:)
  end
end
