-- 場地借用 SQL Server DDL 教學提案。只供閱讀，未連線、未執行或部署。
-- 所有操作仍須用例層檢查角色、時間、狀態、版本與同場地交易鎖。
-- Unicode 文字先由應用層正規化並按 Unicode 碼位計數；實體欄位留足代理字元空間。
CREATE TABLE dbo.DemoRoom (
    RoomId uniqueidentifier NOT NULL,
    Name nvarchar(100) NOT NULL,
    IsActive bit NOT NULL CONSTRAINT DF_DemoRoom_Active DEFAULT (1),
    OpensAt time(0) NOT NULL CONSTRAINT DF_DemoRoom_Open DEFAULT ('08:00:00'),
    ClosesAt time(0) NOT NULL CONSTRAINT DF_DemoRoom_Close DEFAULT ('18:00:00'),
    CONSTRAINT PK_DemoRoom PRIMARY KEY (RoomId),
    CONSTRAINT CK_DemoRoom_Name CHECK (LEN(LTRIM(RTRIM(Name))) > 0),
    CONSTRAINT CK_DemoRoom_Hours CHECK (OpensAt < ClosesAt)
);
GO
CREATE TABLE dbo.DemoBooking (
    BookingId uniqueidentifier NOT NULL,
    RoomId uniqueidentifier NOT NULL,
    RequesterId uniqueidentifier NOT NULL,
    StartsAtUtc datetime2(0) NOT NULL,
    EndsAtUtc datetime2(0) NOT NULL,
    Purpose nvarchar(600) COLLATE Latin1_General_100_CI_AS_SC NOT NULL,
    Status varchar(10) NOT NULL,
    BufferMinutes int NOT NULL CONSTRAINT DF_DemoBooking_Buffer DEFAULT (15),
    CreatedAtUtc datetime2(0) NOT NULL CONSTRAINT DF_DemoBooking_Created DEFAULT (SYSUTCDATETIME()),
    Version rowversion NOT NULL,
    CONSTRAINT PK_DemoBooking PRIMARY KEY (BookingId),
    CONSTRAINT FK_DemoBooking_Room FOREIGN KEY (RoomId) REFERENCES dbo.DemoRoom(RoomId),
    CONSTRAINT CK_DemoBooking_Times CHECK (StartsAtUtc < EndsAtUtc),
    CONSTRAINT CK_DemoBooking_Status CHECK (Status IN ('pending','approved','returned','cancelled')),
    CONSTRAINT CK_DemoBooking_Purpose CHECK (LEN(LTRIM(RTRIM(Purpose))) BETWEEN 1 AND 300),
    CONSTRAINT CK_DemoBooking_Buffer CHECK (BufferMinutes = 15)
);
GO
CREATE TABLE dbo.DemoBookingHistory (
    HistoryId bigint IDENTITY(1,1) NOT NULL,
    BookingId uniqueidentifier NOT NULL,
    ActorId uniqueidentifier NOT NULL,
    ActorRole varchar(20) NOT NULL,
    OccurredAtUtc datetime2(0) NOT NULL CONSTRAINT DF_DemoHistory_Occurred DEFAULT (SYSUTCDATETIME()),
    Action varchar(10) NOT NULL,
    FromStatus varchar(10) NULL,
    ToStatus varchar(10) NOT NULL,
    Reason nvarchar(600) COLLATE Latin1_General_100_CI_AS_SC NULL,
    CONSTRAINT PK_DemoBookingHistory PRIMARY KEY (HistoryId),
    CONSTRAINT FK_DemoHistory_Booking FOREIGN KEY (BookingId) REFERENCES dbo.DemoBooking(BookingId),
    CONSTRAINT CK_DemoHistory_Action CHECK (Action IN ('create','approve','return','resubmit','cancel')),
    CONSTRAINT CK_DemoHistory_Role CHECK (ActorRole IN ('requester','room_manager')),
    CONSTRAINT CK_DemoHistory_From CHECK (FromStatus IS NULL OR FromStatus IN ('pending','approved','returned','cancelled')),
    CONSTRAINT CK_DemoHistory_To CHECK (ToStatus IN ('pending','approved','returned','cancelled')),
    CONSTRAINT CK_DemoHistory_Reason CHECK ((Action = 'return' AND Reason IS NOT NULL AND LEN(LTRIM(RTRIM(Reason))) BETWEEN 1 AND 300) OR (Action <> 'return' AND Reason IS NULL))
);
GO
CREATE TABLE dbo.DemoRequestDedupe (
    ActorId uniqueidentifier NOT NULL,
    IdempotencyKey uniqueidentifier NOT NULL,
    RequestHash binary(32) NOT NULL,
    BookingId uniqueidentifier NOT NULL,
    CreatedAtUtc datetime2(0) NOT NULL,
    ExpiresAtUtc datetime2(0) NOT NULL,
    CONSTRAINT PK_DemoRequestDedupe PRIMARY KEY (ActorId, IdempotencyKey),
    CONSTRAINT FK_DemoDedupe_Booking FOREIGN KEY (BookingId) REFERENCES dbo.DemoBooking(BookingId),
    CONSTRAINT CK_DemoDedupe_Expiry CHECK (ExpiresAtUtc = DATEADD(hour,24,CreatedAtUtc))
);
GO
CREATE INDEX IX_DemoBooking_ApprovedOverlap ON dbo.DemoBooking(RoomId, Status, StartsAtUtc) INCLUDE (EndsAtUtc);
CREATE INDEX IX_DemoBooking_Requester ON dbo.DemoBooking(RequesterId, StartsAtUtc) INCLUDE (Status, RoomId);
CREATE INDEX IX_DemoHistory_Booking ON dbo.DemoBookingHistory(BookingId, OccurredAtUtc, HistoryId);
GO
-- 占用條件（參數化示意，非完整程序）：
-- @BufferMinutes 是新申請的清場分鐘，與新案寫入 BufferMinutes 欄位的值取自同一規則設定（本示範 15），查詢不寫死分鐘數。
-- @NewStartsAtUtc < DATEADD(minute, BufferMinutes, EndsAtUtc)
-- AND DATEADD(minute, @BufferMinutes, @NewEndsAtUtc) > StartsAtUtc
-- AND Status = 'approved' AND BookingId <> @CurrentBookingId
-- 普通索引不能禁止任意區間重疊。所有相關寫入須遵循 D08 的場地交易鎖協定。
-- BEGIN TRANSACTION 後以固定名稱取得 sp_getapplock，LockOwner=Transaction、LockMode=Exclusive。
-- 鎖內重讀版本、角色、狀態、時間與占用，成功更新與新增歷程後才 COMMIT。
-- 鎖失敗或任一步驟失敗回復交易；沒有完整交易程序，不可將本檔當成已實作防重疊。
-- 去重記錄到期只失去重送保證；重用同鍵須在交易內條件置換映射，保留舊案件與歷程。
-- 沒有種子資料、真實帳號、刪除、修復或部署指令。
