{***************************************************************}
{ FIBPlus - component library for direct access to Firebird and }
{ InterBase databases                                           }
{                                                               }
{    FIBPlus is based in part on the product                    }
{    Free IB Components, written by Gregory H. Deatz for        }
{    Hoagland, Longo, Moran, Dunst & Doukas Company.            }
{    mailto:gdeatz@hlmdd.com                                    }
{                                                               }
{    Copyright (c) 1998-2012 Devrace Ltd.                       }
{    Written by Serge Buzadzhy                                  }
{                                                               }
{  Please see the file License.txt for full license information }
{***************************************************************}

unit FIBDataSet;

interface

{$I FIB.inc}

uses
  SysUtils, ibase, IB_Intf, ib_externals, FIB,
  FIBPlatforms,
  FIBProps, FIBFieldsDescr, DB, FIBCacheManage,
  DBCommon, DbConsts, DBParsers,
  FIBDatabase, FIBQuery, FIBMiscellaneous, SqlTxtRtns, FIBLists,
  FIBCloneComponents,
{$IFDEF SUPPORT_ARRAY_FIELD}FIBArray, {$ENDIF}
  FIBInterfaces, FIBEventLists, DSContainer,
  Classes, StdFuncs
{$IFNDEF NO_GUI}
{$IFDEF C23}
  , System.UITypes
{$ELSE}
  , Forms, Controls // IS GUI units
{$ENDIF}
{$ENDIF}
  , FMTBcd, Variants

  ;

const
  BufferCacheSize                = 32; // Allocate cache in this many record chunks
  MinBufferChunksForLimitedCache = 100;

type

{$IFNDEF C25}
  TRecordBuffer = PByte;
{$ENDIF}
  TFIBCustomDataSet = class;
  TFIBDataSet = class;

  TFIBUpdateObjectExecuteOrder = (oeBeforeDefault, oeAfterDefault);

  TFIBUpdateObject = class(TFIBQuery)
  private
    FActive: Boolean;
    FOrderInList: Integer;
    FDataSet: TFIBCustomDataSet;
    FKindUpdate: TUpdateKind;
    FExecuteOrder: TFIBUpdateObjectExecuteOrder;
    procedure SetDataSet(Value: TFIBCustomDataSet);
    procedure SetOrderInList(Value: Integer);
    procedure SetKindUpdate(Value: TUpdateKind);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure ChangeOrderInList(NewOrder: Integer);
    procedure Apply;

  published
    property DataSet: TFIBCustomDataSet read FDataSet write SetDataSet;
    property OrderInList: Integer read FOrderInList write SetOrderInList;
    property KindUpdate: TUpdateKind read FKindUpdate write SetKindUpdate default ukModify;
    property Active: Boolean read FActive write FActive default True;
    property ExecuteOrder: TFIBUpdateObjectExecuteOrder read FExecuteOrder write FExecuteOrder default oeBeforeDefault;
    property ParamCheck default True;
  end;

  TFIBLockStatus = (lsSuccess, lsDeadLock, lsNotExist, lsMultiply, lsUnknownError);
  TFIBLockErrorEvent = procedure(DataSet: TDataSet; LockError: TFIBLockStatus; var ErrorMessage: string; var Action: TDataAction) of object;

  TFIBCacheRefreshKind = (frkEdit, frkInsert);
  TFIBGetSQLTextEvent = procedure(DataSet: TFIBDataSet; var SQLText: string) of object;

  // For generate SQL text
  TFIBIncludeFieldsToSQL = (ifsAllFields, ifsNoBlob, ifsOnlyBlob);

  TFIBFieldStreamArray = array [0 .. 0] of TFIBFieldStream;
  PFIBFieldStreamArray = ^TFIBFieldStreamArray;

  TFIBFieldData = record
    fdIsNull: Boolean;
  end;

  TFIBCachedUpdateStatus = (cusUnmodified, cusModified, cusInserted, cusDeleted, cusUninserted, cusDeletedApplied);

  TFIBRecordData = packed record
    rdRecordNumber: Long;
    rdBookmarkFlag: TBookmarkFlag;
    rdFlags: Byte; // 3 bit - TFIBCachedUpdateStatus, bit 3 - applied, not committed to the cache, bit 7 - calculated fields cached
    rdFields: array [1 .. 1] of TFIBFieldData;
  end;

  PFIBRecordData = ^TFIBRecordData;

  TFIBSavedRecordData = packed record
    rdFlags: Byte;
    rdFields: array [1 .. 1] of TFIBFieldData;
  end;

  PFIBSavedRecordData = ^TFIBSavedRecordData;

  TFIBStringField = class(TStringField)
  private
    FPrepared: Boolean;
    FInSetAsString: Boolean;
    FEmptyStrToNull: Boolean;
    FDefaultValueEmptyString: Boolean;
    FValueLength: Integer;
    FCollateNumber: Byte;
    FCharacterSetName: string;
    FIsDBKey: Boolean;
    FReservedBuffer: TFIBDataBuffer;
    FDataSet: TDataSet;
    function GetAsDB_KEY: string;
    procedure Prepare;
    procedure UnPrepare(Sender: TObject);
    function GetDataToReserveBuffer: Boolean;
    function InternalGetAsString(var IsNull: Boolean): string;
    function CodePage: Word;
  protected
    class procedure CheckTypeSize(Value: Integer); override;
    procedure SetDataSet(ADataSet: TDataSet); override;
    function GetAsString: string; override;
    function GetAsNativeData: FIBByteString;
    procedure SetAsNativeData(const Value: FIBByteString);
    function GetAsVariant: Variant; override;
    procedure SetAsString(const Value: string); override;
    function GetAsAnsiString: AnsiString; override;
    procedure SetAsAnsiString(const Value: AnsiString); override;
    procedure SetSize(Value: Integer); override;
{$IFDEF UNICODE_TO_STRING_FIELDS}
    function GetDataSize: Integer; override;
{$ENDIF}
  public
    destructor Destroy; override;
    function IsDBKey: Boolean;
    function SqlSubType: Integer;
    function CharacterSet: string;
    procedure Clear; override;
    property DefaultValueEmptyString: Boolean read FDefaultValueEmptyString write FDefaultValueEmptyString;
    property AsNativeData: FIBByteString read GetAsNativeData;
    property AsOctetsData: FIBByteString read GetAsNativeData write SetAsNativeData;
  published
    property EmptyStrToNull: Boolean read FEmptyStrToNull write FEmptyStrToNull default false;
  end;

  TFIBWideStringField = class(TWideStringField)
  protected
    FPrepared: Boolean;
    FSqlSubType: Integer;
    FServerSize: Integer;
    FCollateNumber: Byte;
    FCharacterSetName: string;
    FDataSet: TDataSet;
    FEmptyStrToNull: Boolean;
    function GetDataSize: Integer; override;
    procedure Prepare;
    procedure UnPrepare(Sender: TObject);
    procedure SetDataSet(ADataSet: TDataSet); override;
    procedure CopyData(Source, Dest: Pointer); override;
  protected

    FReservedBuffer: TFIBDataBuffer;
    FValueLength: Integer;
    function GetDataToReserveBuffer: Boolean;
    function GetAsNativeData: FIBByteString;
    procedure SetAsNativeData(const Value: FIBByteString);
    function GetAsString: string; override;
    function GetAsWideString: UnicodeString; override;
    function GetAsVariant: Variant; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Clear; override;
    function CharacterSet: string;
    function SqlSubType: Integer;
    function CollateNumber: Byte;
    // Bytes of the column, as TFIBXSQLVAR.ServerSize; DataSize is the UTF-16 buffer
    function ServerSize: Integer;

    property AsNativeData: FIBByteString read GetAsNativeData write SetAsNativeData;

  published
    property EmptyStrToNull: Boolean read FEmptyStrToNull write FEmptyStrToNull default false;

  end;

  TFIBLargeIntField = class(TLargeIntField)
  private
    function GetOldAsInt64: Int64;
  protected
    procedure SetVarValue(const Value: Variant); override;
  public
    property OldValue: Int64 read GetOldAsInt64;
  end;

  // INT128, NUMERIC(19..38) and DECFLOAT fields. DECFLOAT values which TBcd can not
  // hold (NaN, Infinity, more than 64 digits) are read as text by AsString and
  // DisplayText and as Double by AsFloat and Value; AsBCD, AsCurrency, AsInteger
  // and AsLargeInt raise a conversion error for them.
  // DECFLOAT has a floating scale, which TFieldDef can not express: its field defs have
  // Precision 16/34 and Size (scale) 8/17. FIBPlus itself does not normalize values to
  // Size and AsFloat is not rounded to it, but consumers of fixed point values
  // (TClientDataSet: at most 32 digits and a fixed scale) lose the digits out of this
  // range. Set Size of a persistent field for another range, or cast to VARCHAR
  // for exact values.
  TFIBFMTBCDField = class(TFMTBCDField)
  protected
    function GetAsFloat: Double; override;
    function GetAsString: string; override;
    function GetAsVariant: Variant; override;
    procedure GetText(var Text: string; DisplayText: Boolean); override;
    procedure SetAsFloat(Value: Double); override;
  end;

  TFIBIntegerField = class(TIntegerField)
  protected
    function GetAsBoolean: Boolean; override;
    procedure SetAsBoolean(Value: Boolean); override;
  public
    procedure Clear; override;
    constructor Create(AOwner: TComponent); override;
  end;

  TFIBDateField = class(TDateField)
  end;

  TFIBTimeField = class(TTimeField)
  private
    FShowMsec: Boolean;
  protected
    procedure GetText(var Text: string; DisplayText: Boolean); override;
  public
  published
    property ShowMsec: Boolean read FShowMsec write FShowMsec default false;
  end;

  TFIBDateTimeField = class(TDateTimeField)
  private
    FShowMsec: Boolean;
    function GetAsTimeStamp: TTimeStamp;
    procedure SetAsTimeStamp(const Value: TTimeStamp);

  protected
    procedure GetText(var Text: string; DisplayText: Boolean); override;
  public
    property AsTimeStamp: TTimeStamp read GetAsTimeStamp write SetAsTimeStamp;
  published
    property ShowMsec: Boolean read FShowMsec write FShowMsec default false;
  end;

  TFIBBlobField = class(TBlobField)
  private
    FSubType: SmallInt;
    FIsClientCalcField: Boolean;
  protected
    function GetAsVariant: Variant; override;
    function GetBlobId: TISC_QUAD;
    function GetIsNull: Boolean; override;
  public
    function GetBlobInfo: TFIBBlobInfo;
    property SubType: SmallInt read FSubType;
    property Blob_ID: TISC_QUAD read GetBlobId;
  published
    property IsClientField: Boolean read FIsClientCalcField write FIsClientCalcField default false;
  end;

  TFIBMemoField = class(TMemoField)
  private
    FCharSetID: Integer;
    FSubType: SmallInt;
    // UTF-8 also for a Unicode column known from the metadata (psSupportUnicodeBlobs)
    function BlobCodePage: Word;
  protected
    procedure SetAsVariant(const Value: Variant); override;
    function GetAsAnsiString: AnsiString; override;
{$IFDEF C24}
    procedure SetAsAnsiString(const Value: AnsiString); override;
{$ENDIF}
  public
    function GetAsWideString: UnicodeString; override;
    procedure SetAsWideString(const aValue: UnicodeString); override;
    function GetAsVariant: Variant; override;
    function GetAsString: string; override;
    procedure SetAsString(const Value: string); override;
    function GetBlobId: TISC_QUAD;
  public
    function GetBlobInfo: TFIBBlobInfo;
    property SubType: SmallInt read FSubType;
    procedure InternalSetCharSet(aValue: Integer); // Internal use
    property Blob_ID: TISC_QUAD read GetBlobId;
  end;

  TFIBSmallIntField = class(TSmallintField)
  protected
    function GetAsBoolean: Boolean; override;
    procedure SetAsBoolean(Value: Boolean); override;
  end;

  TFIBFloatField = class(TFloatField)
  private
    FRoundByScale: Boolean;
    function GetScale: Integer;
  protected
    procedure SetAsFloat(Value: Double); override;
    procedure GetText(var Text: string; DisplayText: Boolean); override;
  public
    constructor Create(AOwner: TComponent); override;
    property Scale: Integer read GetScale;
  published
    property RoundByScale: Boolean read FRoundByScale write FRoundByScale default True;
  end;

  TFIBBCDField = class(TBCDField)
  private
    FDataAsComp: Boolean;
    FDataSet: TDataSet;
    function HasScaledData: Boolean;
    function ServerType: Integer;
  protected
    procedure LoadRoundByScale(Reader: TReader);
    procedure DefineProperties(Filer: TFiler); override;
    procedure SetDataSet(ADataSet: TDataSet); override;
    class procedure CheckTypeSize(Value: Integer); override;
    function GetAsCurrency: Currency; override;
    function GetAsString: string; override;
    function GetAsVariant: Variant; override;
    function GetDataSize: Integer; override;
    procedure GetText(var Text: string; DisplayText: Boolean); override;
    function GetValue(var Value: Currency): Boolean;
    procedure SetAsString(const Value: string); override;
    procedure SetAsCurrency(Value: Currency); override;
    function GetAsExtended: Extended; override;
    procedure SetAsExtended(Value: Extended); override;
    function GetAsFloat: Double; override;
    procedure SetAsFloat(Value: Double); override;
{$IFDEF C21}
    function GetAsLargeInt: Largeint; override;
    procedure SetAsLargeInt(Value: Largeint); override;
{$ENDIF}
    function GetAsInt64: Int64;
    procedure SetAsInt64(const Value: Int64);
    function GetAsBCD: TBcd; override;
    procedure SetAsBCD(const Value: TBcd); override;
    procedure SetVarValue(const Value: Variant); override;
    function GetInternalData(var ValueIsNull: Boolean): Int64;
    function GetInternalOldData(var OldIsNull: Boolean): Int64;
    function GetData(Buffer: Pointer): Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    procedure AddExtended(const Value: Extended);
    procedure SubtractExtended(const Value: Extended);
    procedure MultiplyExtended(const Value: Extended);
    procedure DivideExtended(const Value: Extended);

    procedure AddBCD(const Value: TBcd);
    procedure SubtractBCD(const Value: TBcd);
    procedure MultiplyBCD(const Value: TBcd);
    procedure DivideBCD(const Value: TBcd);
    property AsInt64: Int64 read GetAsInt64 write SetAsInt64;
    procedure Assign(Source: TPersistent); override;
    function FieldModified: Boolean;
    property AsBcd: TBcd read GetAsBCD write SetAsBCD;
    property AsExtended: Extended read GetAsExtended write SetAsExtended;
    property Value: Variant read GetAsVariant write SetVarValue;
  published
    property Size default 8;

  end;

  TFIBGuidField = class(TGuidField)
  private
    FBuffer: FIBByteString;
    pBuffer: Pointer;
  protected
    class procedure CheckTypeSize(Value: Integer); override;
    procedure SetAsString(const Value: string); override;
    function GetAsGuid: TGUID; {$IFDEF C32}override;{$ENDIF}
    procedure SetAsGuid(const Value: TGUID); {$IFDEF C32}override;{$ENDIF}
    function GetAsVariant: Variant; override;
    procedure SetAsVariant(const Value: Variant); override;

  public
    constructor Create(AOwner: TComponent); override;
    property AsGuid: TGUID read GetAsGuid write SetAsGuid;
  end;

  TFIBBooleanField = class(TBooleanField)
  private
    FStringFalse: string;
    FStringTrue: string;
  protected
    function StoreStrFalse: Boolean;
    function StoreStrTrue: Boolean;

    function GetAsInteger: LongInt; override;
    procedure SetAsString(const Value: string); override;
    procedure SetVarValue(const Value: Variant); override;
    procedure SetAsInteger(Value: LongInt); override;
    procedure SetAsBoolean(Value: Boolean); override;
    function GetDataSize: Integer; override;
    function GetAsString: string; override;
    function GetAsBoolean: Boolean; override;
    function GetAsVariant: Variant; override;

  public
    constructor Create(AOwner: TComponent); override;
  published
    property StringFalse: string read FStringFalse write FStringFalse stored StoreStrFalse;
    property StringTrue: string read FStringTrue write FStringTrue stored StoreStrTrue;

  end;

{$IFDEF SUPPORT_ARRAY_FIELD}
  TFIBArrayField = class(TBytesField)
  private
    FStreamIndex: Integer;
    function GetFIBXSQLVAR: TFIBXSQLVAR;
  protected
    procedure GetText(var Text: string; DisplayText: Boolean); override;
    function GetDimCount: Integer;
    function GetElementType: TFieldType;
    function GetDimension(Index: Integer): TISC_ARRAY_BOUND;
    function GetArraySize: Integer;
    function GetArrayId: TISC_QUAD;
    function GetAsVariant: Variant; override;
    procedure SetAsVariant(const Value: Variant); override;

  public
    constructor Create(AOwner: TComponent); override;
    property DimensionCount: Integer read GetDimCount;
    property ElementType: TFieldType read GetElementType;
    property Dimension[Index: Integer]: TISC_ARRAY_BOUND read GetDimension;
    property ArraySize: Integer read GetArraySize;
    property ArrayID: TISC_QUAD read GetArrayId;
  end;
{$ENDIF}

  TFIBUpdateKinds = set of TUpdateKind;
  TFIBUpdateAction = (uaFail, uaAbort, uaSkip, uaRetry, uaApply, uaApplied);

  TFIBUpdateErrorEvent = procedure(DataSet: TDataSet; E: EFIBError; UpdateKind: TUpdateKind; var UpdateAction: TFIBUpdateAction) of object;
  TFIBUpdateRecordEvent = procedure(DataSet: TDataSet; UpdateKind: TUpdateKind; var UpdateAction: TFIBUpdateAction) of object;

  TFIBAfterUpdateRecordEvent = procedure(DataSet: TDataSet; UpdateKind: TUpdateKind; var Resume: Boolean) of object;

  TFIBUpdateRecordTypes = set of TFIBCachedUpdateStatus;
  TFIBFetchRecordEvent = procedure(FromQuery: TFIBQuery; RecordNumber: Integer; var StopFetching: Boolean) of object;

  TFIBSQLKind = (skModify, skInsert, skDelete, skRefresh, skMerge);
  TFIBDispositionFieldType = (dfNormal, dfRRecNumber);
  TFIBExtLocateOption = (eloCaseInsensitive, eloPartialKey, eloWildCards, eloInSortedDS, eloNearest, eloInFetchedRecords);

  TFIBExtLocateOptions = set of TFIBExtLocateOption;
  TFIBLocateKind = (lkStandard, lkNext, lkPrior);

  TFIBSortFieldInfo = record
    FieldName: string;
    InDataSetIndex: Integer;
    InOrderIndex: Integer;
    Asc: Boolean;
    NullsFirst: Boolean;
  end;

  TFIBDataLink = class(TDetailDataLink)
  private
    FMasterChangedInPost: Boolean;
    function DetailPosting: Boolean;
    procedure ApplyMasterChangedInPost;
  protected
    FDataSet: TFIBCustomDataSet;
  protected
    procedure ActiveChanged; override;
    procedure RecordChanged(Field: TField); override;
    procedure CheckBrowseMode; override;
    procedure DataSetChanged; override;
    function GetDetailDataSet: TDataSet; override;
  public
    constructor Create(ADataSet: TFIBCustomDataSet);
    destructor Destroy; override;
  end;

  TFIBBookmark = packed record
    bRecordNumber: Integer;
    bActiveRecord: Integer;
  end;

  PFIBBookMark = ^TFIBBookmark;
  (*
    * TFIBCustomDataSet - declaration
  *)
  TFIBTransactionKind = (tkReadTransaction, tkUpdateTransaction);
  TFIBCompareFieldValuesFunc = function(Field: TField; const S1, S2: Variant): Integer of object;

  TFIBRecordsPartition = record
    BeginPartRecordNo: Integer;
    EndPartRecordNo: Integer;
    IncludeBof: Boolean;
    IncludeEof: Boolean;
  end;

  PFIBRecordsPartition = ^TFIBRecordsPartition;

  TFIBCacheModelKind = (cmkStandard, cmkLimitedBufferSize);

  TFIBCacheModelOptions = class(TPersistent)
  private
    FOwner: TFIBCustomDataSet;
    FCacheModelKind: TFIBCacheModelKind;
    FBufferChunks: Integer;
    FPlanForDescSQLs: string;
    FBlobCacheLimit: Integer;
    procedure SetBufferChunks(Value: Integer);
    procedure SetCacheModelKind(Value: TFIBCacheModelKind);
  public
    constructor Create(Owner: TFIBCustomDataSet);
  published
    property CacheModelKind: TFIBCacheModelKind read FCacheModelKind write SetCacheModelKind default cmkStandard;
    property BufferChunks: Integer read FBufferChunks write SetBufferChunks default BufferCacheSize;
    property PlanForDescSQLs: string read FPlanForDescSQLs write FPlanForDescSQLs;
    property BlobCacheLimit: Integer read FBlobCacheLimit write FBlobCacheLimit default 0;
  end;

  TFIBUpdateFieldStreams = (ufsCheckIsNull, ufsPost, ufsCancel, ufsClearOldValue);
  TFIBFillClientBlobEvent = procedure(DataSet: TFIBCustomDataSet; Field: TFIBBlobField; Stream: TFIBBlobStream) of object;
  TFIBBlobFieldProcessingEvent = FIBProps.TFIBBlobFieldProcessingEvent;

  TFIBDataSetRunStateValue = (
    drsInCacheRefresh,
    drsInSort,
    drsInOpenByTimer,
    drsInFilterProc,
    drsInGetRecordProc,
    drsInGotoBookMark,
    drsInClone,
    drsInApplyUpdates,
    drsInRefreshClientFields,
    drsDontCheckInactive,
    drsForceCreateCalcFields,
    drsInRefreshRow,
    drsInMoveRecord,
    drsInCacheDelete,
    drsInFetchingAll,
    drsInLoaded,
    drsGetBlobStream,
    drsInLoadFromStream,
    drsInFieldValidate,
    drsInFieldAsData,
    drsInPost
  );
  TFIBDataSetRunState = set of TFIBDataSetRunStateValue; // InternalUse

  TFIBFilteredCacheInfo = record
    AllRecords: Integer;
    FilteredRecords: Integer;
    NonVisibleRecords: TFIBSortedIntegerList;
  end;

{$IFDEF C23}
  TFIBDataEventInfo = NativeInt;
{$ELSE}
  TFIBDataEventInfo = LongInt;
{$ENDIF}

  TFIBCustomDataSet = class({$IFDEF C24}TDataSet{$ELSE}TWideDataSet{$ENDIF}, IFIBParamSource, IFIBDataSet)
  protected
    (*
      * Fields, and internal objects
    *)
    FBase: TFIBBase; // Manages database and transaction
    FStreamsBufferOffset: Integer;
    FStreamsCacheOffset: Integer;
    // array fields have stream slots after the BLOB fields, see FieldStreamIndex
    FArrayFieldCount: Integer;
    FFieldStreamList: TList;
    FOpenedFieldStreams: TList;
    FRecordsCache: TFIBRecordsCache;
    FBufferChunkSize, FBPos, FOBPos, FBEnd, FOBEnd: DWORD;
    FCachedUpdates: Boolean;
    FCalcFieldsOffset: Integer;
    FCurrentRecord: Long;
    FDeletedRecords: Long; // How many records have been deleted?
    FSourceLink: TFIBDataLink;
    FOpen: Boolean; // Is the dataset open?
    FPrepared: Boolean;
    FQDelete, FQInsert, FQRefresh, FQSelect, FQUpdate: TFIBQuery;
    // Dataset management queries
    FRecordBufferSize: Integer;
    FBlockReadSize: Integer;

    FRecordCount: Integer;
    FAllRecordCount: Integer;
    FRecordSize: Integer;
    FDisableScrollCount: Integer;

    FDatabaseDisconnecting, FDatabaseDisconnected, FDatabaseFree: TNotifyEvent;
    FOnUpdateError: TFIBUpdateErrorEvent;
    FOnUpdateRecord: TFIBUpdateRecordEvent;
    FAfterUpdateRecord: TFIBAfterUpdateRecordEvent;
    FTransactionEnding: TNotifyEvent;
    FTransactionEnded: TNotifyEvent;
    FTransactionFree: TNotifyEvent;

    FBeforeStartTr: TNotifyEvent;
    FAfterStartTr: TNotifyEvent;
    FBeforeEndTr: TFIBEndTransactionEvent;
    FAfterEndTr: TFIBEndTransactionEvent;

    FBeforeStartUpdTr: TNotifyEvent;
    FAfterStartUpdTr: TNotifyEvent;
    FBeforeEndUpdTr: TFIBEndTransactionEvent;
    FAfterEndUpdTr: TFIBEndTransactionEvent;

    FUpdateRecordTypes: TFIBUpdateRecordTypes;
    FUniDirectional: Boolean;
    FOnGetRecordError: TDataSetErrorEvent;
    FOptions: TFIBDataSetOptions;
    FDetailConditions: TFIBDetailConditions;
    FInspectRecNo: Integer;
    FTypeDispositionField: TFIBDispositionFieldType;
    // A DECFLOAT value of this field which TBcd can not hold is copied to
    // FRawDecimalData and GetFieldData returns False, see TFIBFMTBCDField
    FRawDecimalField: TField;
    FRawDecimalReturned: Boolean;
    FRawDecimalData: TFB_DEC34;
    FTimerForDetail: TFIBTimer;
    FMasterBlobs: TStringList; // BLOBs sent as master parameters, a TMemoryStream per parameter name
    FScrollTimer: TFIBTimer;
    FDisableCOCount: Integer;
    FDisableCalcFieldsCount: Integer;
    FPrepareOptions: TFIBPrepareOptions;
    FSelectSQLTextChanged: Boolean;
    FRefreshTransactionKind: TFIBTransactionKind;
    FAutoCommit: Boolean;
    FWaitEndMasterInterval: Cardinal;
    FOnFieldChange: TFieldNotifyEvent;
    FOnFillClientBlob: TFIBFillClientBlobEvent;
    FOnBlobFieldRead: TFIBBlobFieldProcessingEvent;
    FOnBlobFieldWrite: TFIBBlobFieldProcessingEvent;
    FWritingBlob: TField;
    FPriorState: TDataSetState;
    FRecordFieldCount: Integer;
    FStringFieldCount: Integer;
    FFilterParser: TFIBExpressionParser;
    FAllowedUpdateKinds: TFIBUpdateKinds;
    FRunState: TFIBDataSetRunState;
    FSimpleBookmark: Integer;
    FCalcFieldsSavedCache: Boolean;
    FFieldOriginRule: TFIBFieldOriginRule;
    FFilteredCacheInfo: TFIBFilteredCacheInfo;

  protected
    FAutoUpdateOptions: TFIBAutoUpdateOptions;
{$IFDEF CSMonitor}
    FCSMonitorSupport: TFIBCSMonitorSupport;
    procedure SetCSMonitorSupport(Value: TFIBCSMonitorSupport);
{$ENDIF}
    function IsDBKeyField(Field: TObject): Boolean;

    procedure CheckDataFields(FieldList: TList; const CallerProc: string);
    procedure PrepareAdditionalSelects;
    function CompareBookMarkAndRecno(BookMark: TBookMark; Rno: Integer; OnlyFields: Boolean = false): Boolean;
    function RefreshAround(BaseQuery: TFIBQuery; var BaseRecNum: Integer;
      IgnoreEmptyBaseQuery: Boolean = True;
      ReopenBaseQuery: Boolean = True): Boolean;
  private
    FCacheModelOptions: TFIBCacheModelOptions;

    FPartition: PFIBRecordsPartition;
    FQCurrentSelect: TFIBQuery;
    FQSelectPart: TFIBQuery;
    FQSelectDescPart: TFIBQuery;
    FQSelectDesc: TFIBQuery;
    FQBookMark: TFIBQuery;
    FStatementTimeout: Cardinal;
    FKeyFieldsForBookMark: TStrings;
    FSortFields: Variant;
    function CanHaveLimitedCache: Boolean;
    function MasterBlobChanged(const ParamName: string; Field: TField): Boolean;
    procedure SetMasterBlobParam(Param: TFIBXSQLVAR; Field: TField);

    procedure SetCacheModelOptions(aCacheModelOptions: TFIBCacheModelOptions);
    procedure SetAutoUpdateOptions(Value: TFIBAutoUpdateOptions);
    function GetBufferChunks: Integer;
    procedure SetBufferChunks(Value: Integer);
    procedure ShiftCurRec;

    function StoreUpdTransaction: Boolean;
    procedure SetOnEndScroll(Event: TDataSetNotifyEvent);
    function HasDefaultFields: Boolean;
    procedure SetHasDefaultFields(Value: Boolean);
    function ConvertFieldData(Field: TField; Source, Dest: Pointer; ToNative: Boolean): Boolean;
    procedure GetRecordCalcFields(Buffer: TRecordBuffer);
    procedure ClearFieldStreamList;

    function CreateInternalQuery(const QName: string): TFIBQuery;
    procedure SetStatementTimeout(Value: Cardinal);
    function GetGroupByString: string;
    function GetMainWhereClause: string;
    procedure SetGroupByString(const Value: string);
    procedure SetMainWhereClause(const Value: string);
    function GetPlanClause: string;
    procedure SetPlanClause(const Value: string);
  protected
    FOnCompareFieldValues: TFIBCompareFieldValuesFunc;
    function CompareFieldValues(Field: TField; const S1, S2: Variant): Integer; virtual;
    function UseGlobalContainer: Boolean;
  public
    function AnsiCompareString(Field: TField; const val1, val2: Variant): Integer;
    function StdAnsiCompareString(Field: TField; const S1, S2: Variant): Integer;
    function StdCompareValues(Field: TField; const S1, S2: Variant): Integer;
  published
    property OnCompareFieldValues: TFIBCompareFieldValuesFunc read FOnCompareFieldValues write FOnCompareFieldValues;
  protected
{$DEFINE FIB_INTERFACE}
{$I FIBDataSetPT.inc}
{$UNDEF FIB_INTERFACE}
  protected
    function GetXSQLVAR(Fld: TField): TXSQLVAR;
    function GetFieldScale(Fld: TNumericField): Short;
    function GetUpdateTransaction: TFIBTransaction;
    (*
      * Routines for managing access to the database, etc... They have
      * nothing to do with TDataset.
    *)
    function AdjustCurrentRecord(Buffer: Pointer; GetMode: TGetMode): TGetResult;
    procedure CheckFieldCompatibility(Field: TField; FieldDef: TFieldDef); override;
    procedure CheckInactive; override;
    procedure CheckEditState;
    procedure UpdateFieldStreams(Buff: Pointer; Operation: TFIBUpdateFieldStreams; ClearModified, ForceWrite: Boolean; Field: TField = nil);
    procedure CallBackBlobWrite(BlobSize: Integer; BytesProcessing: Integer; var Stop: Boolean);
    function StreamFieldCount: Integer;
    function FieldStreamIndex(Field: TField): Integer;
{$IFDEF SUPPORT_ARRAY_FIELD}
    procedure PrepareStreamFields;
    function GetFieldArray(Field: TField): TFIBArray;
    function ReadArrayBuffer(Field: TField; Buffer: PAnsiChar): Boolean;
    procedure WriteArrayBuffer(Field: TField; Buffer: PAnsiChar);
{$ENDIF}
    procedure DoDatabaseDisconnecting(Sender: TObject);
    procedure DoDatabaseDisconnected(Sender: TObject);
    procedure DoDatabaseFree(Sender: TObject);
    procedure DoTransactionEnding(Sender: TObject); virtual;
    procedure DoTransactionEnded(Sender: TObject); virtual;
    procedure DoTransactionFree(Sender: TObject);

    procedure DoBeforeStartTransaction(Sender: TObject);
    procedure DoAfterStartTransaction(Sender: TObject);
    procedure DoBeforeEndTransaction(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);
    procedure DoAfterEndTransaction(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);

    procedure DoBeforeStartUpdateTransaction(Sender: TObject);
    procedure DoAfterStartUpdateTransaction(Sender: TObject);
    procedure DoBeforeEndUpdateTransaction(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);
    procedure DoAfterEndUpdateTransaction(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean); virtual;

    procedure FetchCurrentRecordToBuffer(Qry: TFIBQuery; RecordNumber: Integer; Buffer: TRecordBuffer);
    procedure FetchRecordToCache(Qry: TFIBQuery; RecordNumber: Integer);
    procedure InitDataSetSchema;
    function GetActiveBuf: TRecordBuffer;
    function GetDatabase: TFIBDatabase;
    function GetDBHandle: PISC_DB_HANDLE;
    function GetDeleteSQL: TStrings;
    function GetInsertSQL: TStrings;
    function GetParams: TFIBXSQLDA;
    function GetRefreshSQL: TStrings;
    function GetSelectSQL: TStrings;
    function GetStatementType: TFIBSQLTypes;
    function GetUpdateSQL: TStrings;
    function GetTransaction: TFIBTransaction;
    function GetTRHandle: PISC_TR_HANDLE;

    procedure InternalDeleteRecord(Qry: TFIBQuery; Buff: Pointer); virtual;
{$DEFINE FIB_INTERFACE}
{$I FIBDataSetLocate.inc}
{$UNDEF FIB_INTERFACE}
    function InternalLocate(const KeyFields: string;
      KeyValues: array of Variant; Options: TFIBExtLocateOptions;
      FromBegin: Boolean = false; LocateKind: TFIBLocateKind = lkStandard;
      ResyncToCenter: Boolean = false): Boolean; virtual;

    function InternalLocateForLimCache(const KeyFields: string;
      const KeyValues: array of Variant; Options: TFIBExtLocateOptions;
      LocateKind: TFIBLocateKind = lkStandard; aQLocate: TFIBQuery = nil): Boolean;

    function InternalExtLocate(const KeyFields: string;
      const KeyValues: Variant; Options: TFIBExtLocateOptions;
      LocateKind: TFIBLocateKind): Boolean;

    procedure InternalPostRecord(Qry: TFIBQuery; Buff: Pointer); virtual;
    function InternalRefreshRow(Qry: TFIBQuery; Buff: TRecordBuffer): Boolean;
    function RefreshAppliedRow(Buff: TRecordBuffer): Boolean;
    procedure InternalRevertRecord(RecordNumber: Integer; WithUnInserted: Boolean);
    function GetUpdatesPending: Boolean;
    function CachedFlags(RecordNumber: Integer): PByte;
    function CachedStatus(RecordNumber: Integer): TFIBCachedUpdateStatus;
    // A pending row that is in the database: unmodified, a deleted one cusDeletedApplied
    procedure SetCachedRowApplied(RecordNumber: Integer);
    procedure ClearAppliedMarks;
    // Counts the rows whose cached status says that they wait
    procedure CountCachedUpdates;
    function IsVisibleStat(Buffer: TRecordBuffer): Boolean;
    function IsVisible(Buffer: TRecordBuffer): Boolean; virtual;
    procedure SaveOldBuffer(Buffer: TRecordBuffer);
    procedure SetDatabase(Value: TFIBDatabase);
    procedure LiveChangeDatabase(Value: TFIBDatabase); // internal use
    procedure SetDeleteSQL(Value: TStrings);
    procedure SetInsertSQL(Value: TStrings);
    procedure SetQueryParams(Qry: TFIBQuery; Buffer: Pointer);
    procedure SetRefreshSQL(Value: TStrings);
    procedure SetSelectSQL(Value: TStrings);
    procedure SetUpdateSQL(Value: TStrings);
    procedure SetTransaction(Value: TFIBTransaction);
    procedure LiveChangeTransaction(Value: TFIBTransaction); // internal use
    procedure SetUpdateTransaction(Value: TFIBTransaction); virtual;

    procedure SetUpdateRecordTypes(Value: TFIBUpdateRecordTypes);
    procedure SetUniDirectional(Value: Boolean);
    procedure SetPrepareOptions(Value: TFIBPrepareOptions); virtual;
    procedure SetRefreshTransactionKind(const Value: TFIBTransactionKind);
    procedure SourceChanged;
    procedure SourceDisabled;
  protected
    FParams: TParams;
    procedure SQLChanging(Sender: TObject); virtual;
    procedure ReadRecordCache(RecordNumber: Integer; Buffer: TRecordBuffer; ReadOldBuffer: Boolean; Shift: Integer = 0);
    procedure WriteRecordCache(RecordNumber: Integer; Buffer: TRecordBuffer);
    function GetNewBuffer: TRecordBuffer;
    function GetOldBuffer(aRecordNo: Integer = -1): TRecordBuffer;
  protected
    FValidatingFieldBuffer: TFIBDataBuffer;
    FValidatedField: TField;
    FValidatedRec: Integer;

    FFieldDescrList: TFIBFieldDescrList;
    FFNFields: TStringList;
    (*
      * Routines from TDataset that need to be overridden to use the IB API
      * directly.
    *)

    FIgnoreLocateRecNo: Integer;
    FControlsEnabled: Boolean;
    FOnEnableControls: TDataSetNotifyEvent;
    FOnDisableControls: TDataSetNotifyEvent;
    FOnEndScroll: TDataSetNotifyEvent;
    FCachedActive: Boolean;
    FNeedReloadClientBlobs: Boolean;

    FBeforeCloseEvents: TFIBNotifyEventList;
    FAfterOpenEvents: TFIBNotifyEventList;
    FBeforeOpenEvents: TFIBNotifyEventList;
    procedure SetActive(Value: Boolean); override;
    procedure DataEvent(Event: TDataEvent; Info: TFIBDataEventInfo); override;

    procedure SetStateFieldValue(State: TDataSetState; Field: TField; const Value: Variant); override;
    procedure DoOnDisableControls(DataSet: TDataSet);
    procedure DoOnEnableControls(DataSet: TDataSet);
    function AllocRecordBuffer: TRecordBuffer; override; // abstract
    procedure InternalDoBeforeOpen; virtual;
    procedure DoBeforeOpen; override;
    procedure DoAfterOpen; override;
    procedure DoBeforeClose; override;
    procedure DoAfterClose; override;
    procedure DoBeforeCancel; override;
    procedure DoAfterCancel; override;
    procedure DoBeforeDelete; override;
    procedure DoBeforeEdit; override;
    procedure DoBeforeInsert; override;
    procedure DoBeforeScroll; override;
    procedure DoAfterScroll; override;
    procedure DoBeforePost; override;
    procedure DoAfterPost; override;
    procedure DoAfterDelete; override;
    procedure DoOnEndScroll(Sender: TObject);
    procedure DoOnPostError(DataSet: TDataSet; E: EDatabaseError; var Action: TDataAction); virtual;
    procedure FreeRecordBuffer(var Buffer: TRecordBuffer); override; // abstract
    procedure GetBookmarkData(Buffer: TRecordBuffer; Data: Pointer); override; // abstract
    function GetBookmarkFlag(Buffer: TRecordBuffer): TBookmarkFlag; override; // abstract
    function GetCanModify: Boolean; override;
    function GetDataSource: TDataSource; override;
    function GetFieldClass(FieldType: TFieldType): TFieldClass; override;
    function GetRecNo: Integer; override;
    function GetRealRecNo: Integer;
    function GetCacheRecNo: Integer;
    procedure TryDesignPrepare;

{$IFDEF C24}
    procedure GetBookmarkData(Buffer: TRecordBuffer; Data: TBookMark); override;
    procedure DataConvert(Field: TField; Source: TValueBuffer; {$IFDEF C25}var {$ENDIF}Dest: TValueBuffer; ToNative: Boolean); override;
{$ENDIF}
  protected

    procedure PrepareQuery(KindQuery: TFIBSQLKind);
    procedure PrepareBookMarkSize;
    procedure ClearCalcFields(Buffer: TRecordBuffer); override;
{$IFDEF C25}
    procedure GetCalcFields(Buffer: TRecBuf); override;
{$ELSE}
    procedure GetCalcFields(Buffer: TRecordBuffer); override;
{$ENDIF}
    function GetRecord(Buffer: TRecordBuffer; GetMode: TGetMode; DoCheck: Boolean): TGetResult; override; // abstract
    function GetRecordCount: Integer; override;
    function GetRecordSize: Word; override; // abstract

    procedure InternalAddRecord(Buffer: {$IFDEF C30}TRecBuf{$ELSE}Pointer{$ENDIF}; Append: Boolean); override; // abstract
    procedure InternalCancel; override;
    procedure InternalClose; override; // abstract
    procedure CloseCursor; override;
    procedure InternalDelete; override; // abstract
    procedure InternalFirst; override; // abstract
    procedure InternalHandleException; override; // abstract
    procedure InternalInitFieldDefs; override; // abstract
    procedure InternalInitRecord(Buffer: TRecordBuffer); override; // abstract
    procedure InternalLast; override; // abstract
    procedure InternalOpen; override; // abstract
    procedure InternalPost; override; // abstract
    procedure DoInternalRefresh(Qry: TFIBQuery; Buff: Pointer; ForceFullRefresh: Boolean); virtual;
    procedure InternalRefresh; override;
    procedure InternalSetToRecord(Buffer: TRecordBuffer); override; // abstract
    function IsCursorOpen: Boolean; override; // abstract

    procedure SetBookmarkFlag(Buffer: TRecordBuffer; Value: TBookmarkFlag); override;
    procedure InternalGotoBookmark(BookMark: {$IFDEF C30}TBookMark{$ELSE}Pointer{$ENDIF}); override;
    procedure SetBookmarkData(Buffer: {$IFDEF C30}TRecBuf{$ELSE}TRecordBuffer{$ENDIF}; Data: {$IFDEF C30}TBookMark{$ELSE}Pointer{$ENDIF}); override;
    procedure SetCachedUpdates(Value: Boolean);
    procedure SetDataSource(Value: TDataSource);
    procedure SetOptions(Value: TFIBDataSetOptions);
    procedure SetFieldData(Field: TField; Buffer: Pointer); override; // abstract

    procedure SetRealRecNo(Value: Integer; ToCenter: Boolean = false);
    procedure SetRecNo(Value: Integer); override;
    function MasterFieldsChanged: Boolean; virtual;
    procedure SetParamsFromMaster;
    procedure ForceEndWaitMaster;

    // Filter works
    procedure SetFiltered(Value: Boolean); override;
    procedure ExprParserCreate(const Text: string; Options: TFilterOptions);
    procedure SetFilterData(const Text: string; Options: TFilterOptions);
    procedure SetFilterOptions(Value: TFilterOptions); override;
    procedure SetFilterText(const Value: string); override;
    //

  protected
    FIsClientSorting: Boolean;

    FBeforeFetchRecord: TFIBFetchRecordEvent;
    FAfterFetchRecord: TFIBFetchRecordEvent;
    FRelationTables: TStringList;
    FCountUpdatesPending: Integer;
{$IFNDEF NO_GUI}
    FSQLScreenCursor: TCursor;
{$ENDIF}
    FSQLs: TFIBSQLs;
    procedure SetBeforeFetchRecord(Value: TFIBFetchRecordEvent);
    function GetAllFetched: Boolean;
    procedure OpenByTimer(Sender: TObject);
    procedure DoCloseOpen(Sender: TObject);
    function GetWaitEndMasterScroll: Boolean;
    procedure SetWaitEndMasterScroll(Value: Boolean);
    function GetDetailConditions: TFIBDetailConditions;
    procedure SetDetailConditions(Value: TFIBDetailConditions);

    function IsSorted: Boolean;
    procedure DoOnSelectFetch(RecordNumber: Integer; var StopFetching: Boolean);
    procedure PrepareAdditionalInfo;
    procedure RefreshMasterDS;
    procedure AutoStartUpdateTransaction;
    procedure AutoCommitUpdateTransaction;
    (*
      * Properties that are protected in TFIBCustomDataSet, but should be,
      * at some level, made visible. These are good candidates for
      * being made *public*.

    *)

    property Params: TFIBXSQLDA read GetParams;
    property Prepared: Boolean read FPrepared;
    property QDelete: TFIBQuery read FQDelete;
    property QInsert: TFIBQuery read FQInsert;
    property QRefresh: TFIBQuery read FQRefresh;
    property QSelect: TFIBQuery read FQSelect;
    property QUpdate: TFIBQuery read FQUpdate;
    property StatementType: TFIBSQLTypes read GetStatementType;
    property UpdatesPending: Boolean read GetUpdatesPending;

    property BufferChunks: Integer read GetBufferChunks write SetBufferChunks;

    property CachedUpdates: Boolean read FCachedUpdates write SetCachedUpdates default false;
    property DeleteSQL: TStrings read GetDeleteSQL write SetDeleteSQL;
    property InsertSQL: TStrings read GetInsertSQL write SetInsertSQL;
    property RefreshSQL: TStrings read GetRefreshSQL write SetRefreshSQL;
    property SelectSQL: TStrings read GetSelectSQL write SetSelectSQL;
    property UniDirectional: Boolean read FUniDirectional write SetUniDirectional default false;
    property UpdateRecordTypes: TFIBUpdateRecordTypes read FUpdateRecordTypes
    write SetUpdateRecordTypes default [cusUnmodified, cusModified,
      cusInserted];
    property UpdateSQL: TStrings read GetUpdateSQL write SetUpdateSQL;
    // -- Events
    property DatabaseDisconnecting: TNotifyEvent read FDatabaseDisconnecting write FDatabaseDisconnecting;
    property DatabaseDisconnected: TNotifyEvent read FDatabaseDisconnected write FDatabaseDisconnected;
    property DatabaseFree: TNotifyEvent read FDatabaseFree write FDatabaseFree;
    property OnUpdateError: TFIBUpdateErrorEvent read FOnUpdateError write FOnUpdateError;
    property OnUpdateRecord: TFIBUpdateRecordEvent read FOnUpdateRecord write FOnUpdateRecord;
    property AfterUpdateRecord: TFIBAfterUpdateRecordEvent read FAfterUpdateRecord write FAfterUpdateRecord;
    property TransactionEnding: TNotifyEvent read FTransactionEnding write FTransactionEnding;
    property TransactionEnded: TNotifyEvent read FTransactionEnded write FTransactionEnded;
    property TransactionFree: TNotifyEvent read FTransactionFree write FTransactionFree;
    property DisableCOCount: Integer read FDisableCOCount;
    property CacheModelOptions: TFIBCacheModelOptions read FCacheModelOptions write SetCacheModelOptions;
  private

    function GetConditions: TFIBConditions;
    procedure SetConditions(Value: TFIBConditions);
    function GetOrderString: string;
    procedure SetOrderString(const OrderTxt: string);
    function GetFieldsString: string;
    procedure SetFieldsString(const Value: string);

  public
    function FN(const FieldName: string): TField; // FindField
    function FBN(const FieldName: string): TField; // FieldByName
    procedure SwapRecords(Recno1, Recno2: Integer);
    function GetCacheSize: Integer;
    procedure ApplyConditions(Reopen: Boolean = false);
    procedure CancelConditions;

    property OrderClause: string read GetOrderString write SetOrderString;
    property FieldsClause: string read GetFieldsString write SetFieldsString;
    property GroupByClause: string read GetGroupByString write SetGroupByString;
    property MainWhereClause: string read GetMainWhereClause write SetMainWhereClause;
    property PlanClause: string read GetPlanClause write SetPlanClause;

    property Conditions: TFIBConditions read GetConditions write SetConditions;

  public
    // public declarations

    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Loaded; override;

    property AutoUpdateOptions: TFIBAutoUpdateOptions read FAutoUpdateOptions write SetAutoUpdateOptions;

  protected
    FLockResync: Integer;
    function NeedMoveRecordToOrderPos: Boolean;
    procedure MoveRecordToOrderPos;
    procedure CreateDetailTimer;
    procedure CreateScrollTimer;
  protected
    procedure ChangeScreenCursor(var OldCursor: Integer);
    procedure RestoreScreenCursor(const OldCursor: Integer);
    // Zone of a TIME/TIMESTAMP WITH TIME ZONE value for an SQL literal: '' for the session zone,
    // NULL and other fields
    function TimeZoneFieldLiteralZone(Field: TField; Old: Boolean): string;
  public
    property RunState: TFIBDataSetRunState read FRunState;
    procedure Resync(Mode: TResyncMode); override;
    function BookmarkValid(BookMark: TBookMark): Boolean; override;
{$IFDEF C24}
    function GetFieldData(Field: TField; {$IFDEF C25}var {$ENDIF}Buffer: TValueBuffer): Boolean; override;
    procedure SetFieldData(Field: TField; Buffer: TValueBuffer); override;
{$ENDIF}
    procedure Post; override;
    function SetRecordPosInBuffer(NewPos: Integer): Integer;

    procedure CloseOpen(const DoFetchAll: Boolean);
    procedure StartTransaction;
    procedure BatchInput(InputObject: TFIBBatchInputStream; SQLKind: TFIBSQLKind = skInsert);
    procedure BatchOutput(OutputObject: TFIBBatchOutputStream);
    function CachedUpdateStatus: TFIBCachedUpdateStatus;
    procedure CancelUpdates; virtual;
    procedure CheckDatasetClosed(const Reason: string);
    procedure CheckDatasetOpen(const Reason: string);
    procedure CheckNotUniDirectional;
    procedure FetchAll;
    procedure Prepare; virtual;
    procedure UnPrepare;
    procedure RecordModified(Value: Boolean);

    procedure RevertRecord;
    procedure Undelete;
    procedure DisableScrollEvents;
    procedure EnableScrollEvents;
    procedure DisableCloseOpenEvents;
    procedure EnableCloseOpenEvents;

    procedure DisableCalcFields;
    procedure EnableCalcFields;

{$IFDEF SUPPORT_ARRAY_FIELD}
    function ArrayFieldValue(Field: TField): Variant;
    procedure SetArrayValue(Field: TField; Value: Variant);
    function GetElementFromValue(Field: TField; Indexes: array of Integer): Variant;
    procedure SetArrayElementValue(Field: TField; Value: Variant; Indexes: array of Integer);
{$ENDIF}
    function GetRelationTableName(Field: TObject): string;
    function GetRelationFieldName(Field: TObject): string;

    procedure MoveRecord(OldRecno, NewRecno: Integer; NeedResync: Boolean = True); virtual;

    procedure DoSortEx(Fields: array of Integer; Ordering: array of Boolean); overload;
    procedure DoSortEx(Fields: TStrings; Ordering: array of Boolean); overload;

    procedure DoSort(Fields: array of const; Ordering: array of Boolean); virtual;

    function CreateCalcField(FieldClass: TFieldClass; const aName, aFieldName: string; aSize: Integer): TField;
    function CreateLookUpField(FieldClass: TFieldClass;
      const aName, aFieldName: string; aSize: Integer; aLookupDataSet: TDataSet;
      const aKeyFields, aLookupKeyFields, aLookupResultField: string): TField;
    function GetFieldOrigin(Fld: TField): string;
    function FieldByOrigin(const aOrigin: string): TField; overload;
    function FieldByOrigin(const TableName, FieldName: string): TField; overload;
    function FieldByRelName(const FName: string): TField;
    function ReadySelectText: string;
    function TableAliasForField(const aFieldName: string): string;
    function SQLFieldName(const aFieldName: string): string;
    procedure RestoreMacroDefaultValues;

    function IsComputedField(Fld: Variant): Boolean;
    function DomainForField(Fld: Variant): string;
    // Sort Info
    function SortInfoIsValid: Boolean;
    function IsSortedField(Field: TField; var FieldSortOrder: TFIBSortFieldInfo): Boolean;
    function SortFieldsCount: Integer;
    function SortFieldInfo(OrderIndex: Integer): TFIBSortFieldInfo;
    function SortedFields: string;
    property SortFields: Variant read FSortFields;
    property Sorted: Boolean read IsSorted;
    property RelationTables: TStringList read FRelationTables;
    property CachedActive: Boolean read FCachedActive;
  public
    // public routines overridden from TDataSet
    function CompareBookmarks(Bookmark1, Bookmark2: TBookMark): Integer; override;
    function BlobModified(Field: TField): Boolean;
    function CreateBlobStream(Field: TField; Mode: TBlobStreamMode): TStream; override;
    function GetRecordFieldInfo(Field: TField; var TableName, FieldName: string; var RecordKeyValues: TFIBVariantArray): Boolean;

    function GetCurrentRecord(Buffer: TRecordBuffer): Boolean; override;
    function GetBlobFieldData(FieldNo: Integer; var Buffer: TBlobByteData): Integer; override; // MIDAS
    function GetFieldData(Field: TField; Buffer: Pointer): Boolean; override; // abstract
{$IFNDEF C24}
    procedure DataConvert(Field: TField; Source, Dest: Pointer; ToNative: Boolean); override;
{$ENDIF}
    function GetStateFieldValue(State: TDataSetState; Field: TField): Variant; override;
    procedure DoFieldValidate(Field: TField; Buffer: Pointer);

    function RecordFieldValue(Field: TField; RecNumber: Integer): Variant; overload;
    function RecordFieldValue(Field: TField; aBookmark: TBookMark): Variant; overload;
    // -1 for calculated and lookup fields
    function StringFieldCharSetID(Field: TField): Integer;
    function StringFieldCodePage(Field: TField): Word;
    // -1 for binary BLOB, calculated and lookup fields
    function BlobFieldCharSetID(Field: TField): Integer;
    function BlobFieldCodePage(Field: TField): Word;
    // SQL_xxx type of the column, 0 for calculated and lookup fields
    function FieldSQLType(Field: TField): Integer;
    // Zone of a TIME/TIMESTAMP WITH TIME ZONE value of the record the field reads, False for NULL
    // and other fields; ExtOffset is FBUnresolvedOffset for a value not resolved by the server yet
    function TimeZoneFieldZone(Field: TField; Old: Boolean; out ZoneID: Word; out ExtOffset: SmallInt): Boolean;

    function ExtLocate(const KeyFields: string; const KeyValues: Variant; Options: TFIBExtLocateOptions): Boolean;

    function Locate(const KeyFields: string; const KeyValues: Variant; Options: TLocateOptions): Boolean; override;

    function LocatePrior(const KeyFields: string; const KeyValues: Variant; Options: TLocateOptions): Boolean; // Sister function to Locate

    function LocateNext(const KeyFields: string; const KeyValues: Variant; Options: TLocateOptions): Boolean; // Sister function to Locate
    function ExtLocateNext(const KeyFields: string; const KeyValues: Variant;
      Options: TFIBExtLocateOptions): Boolean; // Sister function to ExtLocate

    function ExtLocatePrior(const KeyFields: string; const KeyValues: Variant;
      Options: TFIBExtLocateOptions): Boolean; // Sister function to ExtLocate

    procedure RefreshFilters;

    function Lookup(const KeyFields: string; const KeyValues: Variant; const ResultFields: string): Variant; override;
    function Translate(Src, Dest: PAnsiChar; ToOem: Boolean): Integer; override;
    function UpdateStatus: TUpdateStatus; override;
    function CanEdit: Boolean; virtual;
    function CanInsert: Boolean; virtual;
    function CanDelete: Boolean; virtual;
    function IsSequenced: Boolean; override; // Scroll bar
{$IFNDEF C27}
    // TDataSet.DefaultFields is a flag that is stale while the dataset is inactive; XE6+ computes it
    property DefaultFields: Boolean read HasDefaultFields;
{$ENDIF}
  public
{$IFDEF CSMonitor}
    procedure SetCSMonitorSupportToQ;
{$ENDIF}
    procedure CacheDelete;
    procedure CacheOpen;
    procedure RefreshClientFields(ForceCalc: Boolean = True);
    function CreateCalcFieldAs(Field: TField): TField;
    procedure CopyFieldsStructure(Source: TFIBCustomDataSet; RecreateFields: Boolean);
    procedure CopyFieldsProperties(Source, Destination: TFIBCustomDataSet);
    procedure AssignProperties(Source: TFIBCustomDataSet);

    procedure OpenAsClone(DataSet: TFIBCustomDataSet);
    procedure Clone(DataSet: TFIBCustomDataSet; RecreateFields: Boolean; FullCopyProperties: Boolean = false);
    function CanCloneFromDataSet(DataSet: TFIBCustomDataSet): Boolean;

    function PrimaryKeyFields(const TableName: string; RelFieldName: Boolean = false): string;
    function FetchNext(FetchCount: Integer): Integer;
    procedure ReopenLocate(const LocateFieldNames: string);
    function AllFieldValues: Variant;
    procedure ExportDataToScript(OutPut: TStrings; TableName: string = ''; AllFields: Boolean = false);
    procedure ExportDataToScriptFile(const FileName: string; TableName: string = ''; AllFields: Boolean = false);
  protected
    procedure InternalFullRefresh(NeedResync: Boolean = True; ReopenRefreshSQL: Boolean = True);
  public
    procedure FullRefresh;
  private
    FMasSourceDisableCount: Integer;
  public
    procedure DisableMasterSource;
    procedure EnableMasterSource;
    function MasterSourceDisabled: Boolean;

    property CacheSize: Integer read GetCacheSize;
    // Public properties
    property DBHandle: PISC_DB_HANDLE read GetDBHandle;
    property TRHandle: PISC_TR_HANDLE read GetTRHandle;
    property AllFetched: Boolean read GetAllFetched;
    property WaitEndMasterInterval: Cardinal read FWaitEndMasterInterval write FWaitEndMasterInterval;
    property WaitEndMasterScroll: Boolean read GetWaitEndMasterScroll write SetWaitEndMasterScroll;
    property CountUpdatesPending: Integer read FCountUpdatesPending;
  public
    { IFIBParamSource }
    function ParamCount: Integer;
    function ParamName(ParamIndex: Integer): string;
    function FieldsCount: Integer;
    function FieldName(FieldIndex: Integer): string;
    function FieldExist(const FieldName: string; var FieldIndex: Integer): Boolean;
    function ParamExist(const ParamName: string; var ParamIndex: Integer): Boolean;
    function FieldValue(const FieldName: string; Old: Boolean): Variant; overload;
    function FieldValue(const FieldIndex: Integer; Old: Boolean): Variant; overload;
    function ParamValue(const ParamName: string): Variant; overload;
    function DefMacroValue(const MacroName: string): string;
    function ParamValue(const ParamIndex: Integer): Variant; overload;
    procedure SetParamValue(const ParamIndex: Integer; aValue: Variant);
    procedure SetParamValues(const ParamValues: array of Variant); overload;
    procedure SetParamValues(const ParamNames: string; ParamValues: array of Variant); overload;

    function IEof: Boolean;
    procedure INext;
    procedure ParseParamToFieldsLinks(Dest: TStrings); virtual;
  protected
    procedure LoadRepositoryInfo; virtual;

    { END  IFIBParamSource }

  public
    (*
      * Published properties implemented in TFIBCustomDataSet
    *)
    // -- Properties

    property Transaction: TFIBTransaction read GetTransaction write SetTransaction;
    property Database: TFIBDatabase read GetDatabase write SetDatabase;
    property StatementTimeout: Cardinal read FStatementTimeout write SetStatementTimeout default 0;
    property BeforeFetchRecord: TFIBFetchRecordEvent read FBeforeFetchRecord write SetBeforeFetchRecord;
    property AfterFetchRecord: TFIBFetchRecordEvent read FAfterFetchRecord write FAfterFetchRecord;
    property OnGetRecordError: TDataSetErrorEvent read FOnGetRecordError write FOnGetRecordError;
    property Options: TFIBDataSetOptions read FOptions write SetOptions
    stored false;
    property FieldOriginRule: TFIBFieldOriginRule read FFieldOriginRule write FFieldOriginRule default forTableAndFieldName;

    property DetailConditions: TFIBDetailConditions read GetDetailConditions write SetDetailConditions stored false;

    property UpdateTransaction: TFIBTransaction read GetUpdateTransaction write SetUpdateTransaction stored StoreUpdTransaction;
    property PrepareOptions: TFIBPrepareOptions read FPrepareOptions write SetPrepareOptions stored false;
    property AutoCommit: Boolean read FAutoCommit write FAutoCommit default false;
    property OnFieldChange: TFieldNotifyEvent read FOnFieldChange write FOnFieldChange;
    property OnEnableControls: TDataSetNotifyEvent read FOnEnableControls write FOnEnableControls;
    property OnDisableControls: TDataSetNotifyEvent read FOnDisableControls write FOnDisableControls;
    property OnEndScroll: TDataSetNotifyEvent read FOnEndScroll write SetOnEndScroll;
    property OnFillClientBlob: TFIBFillClientBlobEvent read FOnFillClientBlob write FOnFillClientBlob;
    property OnReadBlobField: TFIBBlobFieldProcessingEvent read FOnBlobFieldRead write FOnBlobFieldRead;
    property OnWriteBlobField: TFIBBlobFieldProcessingEvent read FOnBlobFieldWrite write FOnBlobFieldWrite;

{$IFNDEF NO_GUI}
    property SQLScreenCursor: TCursor read FSQLScreenCursor write FSQLScreenCursor default crDefault;
{$ENDIF}
    property SQLs: TFIBSQLs read FSQLs write FSQLs stored false;
    property RefreshTransactionKind: TFIBTransactionKind
    read FRefreshTransactionKind write SetRefreshTransactionKind
    default tkReadTransaction;

    property BeforeStartTransaction: TNotifyEvent read FBeforeStartTr write FBeforeStartTr;
    property AfterStartTransaction: TNotifyEvent read FAfterStartTr write FAfterStartTr;
    property BeforeEndTransaction: TFIBEndTransactionEvent read FBeforeEndTr write FBeforeEndTr;
    property AfterEndTransaction: TFIBEndTransactionEvent read FAfterEndTr write FAfterEndTr;

    property BeforeStartUpdateTransaction: TNotifyEvent read FBeforeStartUpdTr write FBeforeStartUpdTr;
    property AfterStartUpdateTransaction: TNotifyEvent read FAfterStartUpdTr write FAfterStartUpdTr;
    property BeforeEndUpdateTransaction: TFIBEndTransactionEvent read FBeforeEndUpdTr write FBeforeEndUpdTr;
    property AfterEndUpdateTransaction: TFIBEndTransactionEvent read FAfterEndUpdTr write FAfterEndUpdTr;

    property AllowedUpdateKinds: TFIBUpdateKinds read FAllowedUpdateKinds write FAllowedUpdateKinds default [ukModify, ukInsert, ukDelete];
{$IFDEF CSMonitor}
    property CSMonitorSupport: TFIBCSMonitorSupport read FCSMonitorSupport write SetCSMonitorSupport;
{$ENDIF}
  private
    FRecordCountQuery: TFIBQuery;
    FLockQuery: TFIBQuery;
    FDataSet_ID: Integer;
    FLoadedDataSet_ID: Integer;
    FDefaultFormats: TFIBFormatFields;
    FOnLockError: TFIBLockErrorEvent;
    FUserOnPostError: TDataSetErrorEvent;
    FUserOnDeleteError: TDataSetErrorEvent;
    FOnLockSQLText: TFIBGetSQLTextEvent;
    // lists of UpdateObjects
    FUpdates: TList;
    FDeletes: TList;
    FInserts: TList;

    FHaveUncommitedChanges: Boolean;
    FHaveRollbackedChanges: Boolean;

    FDescription: string;
    FOnAskRecordCount: TFIBGetSQLTextEvent;
    FOnApplyDefaultValue: TFIBApplyDefaultValueEvent;
    FSQLTextChanges: Integer;
    FBlobsUpdate: TFIBUpdateObject;
    FOnApplyFieldRepository: TFIBApplyFieldRepositoryEvent;
    FContainer: TDataSetsContainer;
    FDefaultsInited: Boolean;
    FParamsForFields: array of TFIBXSQLVAR;
    FGeneratorBeUsed: Boolean;

    FMidasCommandText: WideString;
    FMidasOutParams: TParams;
    FMidasOutParamsPending: Boolean;

    FBlockContextCount: Integer;
    FBlockSize: Integer;
    FExecBlockStatement: TStrings;

    procedure ClearMidasCommand;
    procedure SetContainer(Value: TDataSetsContainer);
    // UpdateObjects support
    function UpdateObjectsList(KindUpdate: TUpdateKind): TList;
    procedure SynchronizeUpdateObjectsOrder(List: TList);
    procedure SetDataSet_ID(Value: Integer);
    function GetFieldForTable(const Relation: string): TField;
    function WillGenerateSQLs: Boolean;
    function GetFIBVersion: string;
    procedure SetFIBVersion(const Value: string);
    // =Succes add to execblock
    function AddStatementToExecuteBlock(SK: TFIBSQLKind): Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    function GetVisibleRecno: Integer;
    procedure SetVisibleRecno(Value: Integer);
    procedure DoOnDeleteError(DataSet: TDataSet; E: EDatabaseError; var Action: TDataAction);

    // IProviderSupport
{$IFDEF C24}
    function PSGetTableName: string; override;
    function PSGetKeyFields: string; override;
    function PSGetQuoteChar: string; override;
    procedure PSSetCommandText(const CommandText: string); override;
    function PSGetCommandText: string; override;
{$ELSE}
    procedure PSSetCommandText(const CommandText: WideString); override;
    function PSGetTableNameW: WideString; override;
    function PSGetKeyFieldsW: WideString; override;
    function PSGetQuoteCharW: WideString; override;
    function PSGetCommandTextW: WideString; override;
{$ENDIF}
    function PSGetUpdateException(E: Exception; Prev: EUpdateError): EUpdateError; override;
    function PSInTransaction: Boolean; override;
    function PSIsSQLBased: Boolean; override;
    function PSIsSQLSupported: Boolean; override;
    procedure PSStartTransaction; override;
    procedure PSEndTransaction(Commit: Boolean); override;
    procedure PSReset; override;
    function PSUpdateRecord(UpdateKind: TUpdateKind; Delta: TDataSet): Boolean; override;
    function PSExecuteStatement(const ASQL:
      {$IFDEF C24} string{$ELSE} WideString{$ENDIF}; AParams: TParams;
      ResultSet: Pointer = nil): Integer; override;
    procedure PSExecute; override;
    function PSGetParams: TParams; override;
    procedure PSSetParams(AParams: TParams); override;

    procedure AddedFilterRecord(DataSet: TDataSet; var Accept: Boolean); virtual;

    procedure DoAfterInsert; override;
    procedure DoAfterEdit; override;
    procedure DoOnNewRecord; override;
    procedure DoOnCalcFields; override;
    procedure DoBeforeRefresh; override;
    procedure DoAfterRefresh; override;

    procedure DoOnApplyDefaultValue(Field: TField; var Applied: Boolean); dynamic;

    procedure UpdateFieldsProps; virtual;

    procedure ClearModifiedFlags(Kind: Byte; NeedRefreshFields: Boolean = True);
    procedure CloseProtect;
    function RaiseLockError(LockError: TFIBLockStatus; ExceptMessage: string): TDataAction;
  public
    function RecordCountFromSrv: Integer; dynamic;
    function VisibleRecordCount: Integer;
    function VisibleRecnoToRecno(VisRN: Integer): Integer;

    // Exist active Update objects
    function ExistActiveUpdateObjects(KindUpdate: TUpdateKind): Boolean;

    function AddUpdateObject(Value: TFIBUpdateObject): Integer;
    procedure RemoveUpdateObject(Value: TFIBUpdateObject);

    function ParamByName(const ParamName: string): TFIBXSQLVAR;
    function FindParam(const ParamName: string): TFIBXSQLVAR;

    function RecordStatus(RecNumber: Integer): TUpdateStatus;
    procedure CloneRecord(SrcRecord: Integer; IgnoreFields: array of const);
    procedure CloneCurRecord(IgnoreFields: array of const);
    // Cached Routine
    procedure CommitUpdatesToCache; // Clear CU buffers
    // Send Updates to Base
    procedure ApplyUpdatesToDatabase(DontChangeCacheFlags: Boolean = True);
    procedure ApplyUpdates;

    // SaveLoad Buffer functions
    procedure SaveToStream(Stream: TStream; SeekBegin: Boolean; AddInfo: AnsiString = '');
    procedure LoadFromStream(Stream: TStream; SeekBegin: Boolean); overload;
    procedure LoadFromStream(Stream: TStream; SeekBegin: Boolean; var AddInfo: AnsiString); overload;

    procedure SaveToFile(const FileName: string; AddInfo: AnsiString = '');
    procedure LoadFromFile(const FileName: string); overload;
    procedure LoadFromFile(const FileName: string; var AddInfo: AnsiString); overload;

    function LockRecord(RaiseErr: Boolean = True): TFIBLockStatus;
    function FieldByFieldNo(FieldNo: Integer): TField;
    function ParamNameCount(const aParamName: string): Integer;
    procedure ExecUpdateObjects(KindUpdate: TUpdateKind; Buff: TRecordBuffer; aExecuteOrder: TFIBUpdateObjectExecuteOrder);
    procedure OpenWP(const ParamValues: array of Variant); overload;
    procedure OpenWP(const ParamNames: string; const ParamValues: array of Variant); overload;
    procedure OpenWPS(const ParamSources: array of IFIBParamSource);

    procedure ReOpenWP(const ParamValues: array of Variant); overload;
    procedure ReOpenWP(const ParamNames: string; const ParamValues: array of Variant); overload;
    procedure ReOpenWPS(const ParamSources: array of IFIBParamSource);

    procedure BatchRecordToQuery(ToQuery: TFIBQuery);
    procedure BatchAllRecordsToQuery(ToQuery: TFIBQuery);
    procedure AutoGenerateSQLText(ForState: TDataSetState);

    function GenerateSQLText(const TableName, KeyFieldNames: string;
      SK: TFIBSQLKind; IncludeFields: TFIBIncludeFieldsToSQL = ifsAllFields;
      ReturningFields: TFIBReturningFields = []): string;

    function GenerateSQLTextNoParams(const TableName, KeyFieldNames: string; SK: TFIBSQLKind): string;

    // Where All
    function GenerateSQLTextWA(const TableName: string; SK: TFIBSQLKind; IncludeFields: TFIBIncludeFieldsToSQL = ifsAllFields): string;
    procedure GenerateUpdateBlobsSQL;
    procedure GenerateSQLs;
    function CanGenerateSQLs: Boolean;

    // AutoUpdate operations
    function KeyField: TField;
    function SqlTextGenID: string;
    procedure IncGenerator; virtual;

    function AllKeyFields(const TableName: string): string;

    procedure CacheModify(aFields: array of Integer; Values: array of Variant; KindModify: Byte);

    procedure CacheEdit(aFields: array of Integer; Values: array of Variant);
    procedure CacheAppend(aFields: array of Integer; Values: array of Variant); overload;
    procedure CacheAppend(Value: Variant; DoRefresh: Boolean = False); overload;

    procedure CacheInsert(aFields: array of Integer; Values: array of Variant); overload;
    procedure CacheInsert(Value: Variant; DoRefresh: Boolean = False); overload;

    procedure CacheRefresh(FromDataSet: TDataSet; Kind: TFIBCacheRefreshKind; FieldMap: TStrings);
    procedure CacheRefreshByArrMap(FromDataSet: TDataSet; Kind: TFIBCacheRefreshKind; const SourceFields, DestFields: array of string);
    procedure RefreshFromQuery(RefreshQuery: TFIBQuery; const KeyFields: string;
      IsDeletedRecords: Boolean = False;
      DoAdditionalRefreshRec: Boolean = False);

    procedure RefreshFromDataSet(RefreshDataSet: TDataSet;
      const KeyFields: string; IsDeletedRecords: Boolean = False;
      DoAdditionalRefreshRec: Boolean = False);

    function RecordFieldAsFloat(Field: TField; RecNumber: Integer; IsVisibleRecordNum: Boolean = True): Double;

    property HasUncommitedChanges: Boolean read FHaveUncommitedChanges;
    property HaveRollbackedChanges: Boolean read FHaveRollbackedChanges;
    property AllRecordCount: Integer read FAllRecordCount;
    property VisibleRecno: Integer read GetVisibleRecno write SetVisibleRecno;

    property DefaultFormats: TFIBFormatFields read FDefaultFormats write FDefaultFormats;
    property OnPostError: TDataSetErrorEvent read FUserOnPostError write FUserOnPostError;
    property OnDeleteError: TDataSetErrorEvent read FUserOnDeleteError write FUserOnDeleteError;
    property OnLockError: TFIBLockErrorEvent read FOnLockError write FOnLockError;
    property DataSet_ID: Integer read FDataSet_ID write SetDataSet_ID default 0;
    property Description: string read FDescription write FDescription;
    property Container: TDataSetsContainer read FContainer write SetContainer;
    property OnAskRecordCount: TFIBGetSQLTextEvent read FOnAskRecordCount write FOnAskRecordCount;
    property About: string read GetFIBVersion write SetFIBVersion stored False;
    property OnApplyDefaultValue: TFIBApplyDefaultValueEvent read FOnApplyDefaultValue write FOnApplyDefaultValue;
    property OnApplyFieldRepository: TFIBApplyFieldRepositoryEvent read FOnApplyFieldRepository write FOnApplyFieldRepository;
    property OnLockSQLText: TFIBGetSQLTextEvent read FOnLockSQLText write FOnLockSQLText;
  end;

  TFIBDataSet = class(TFIBCustomDataSet)
  private
    function DoStoreActive: Boolean;
  public
    property Params;
    property Prepared;
    property QDelete;
    property QInsert;
    property QRefresh;
    property QSelect;
    property QUpdate;
    property StatementType;
    property UpdatesPending;
  public
    property Bof;
    property BookMark;
    property Designer;
    property Eof;
    property FieldCount;
    property FieldDefs;
    property Fields;
    property FieldValues;
    property Modified;
    property RecordCount;
    property State;
    property BufferChunks;
  published
    property CachedUpdates;
    property UniDirectional;
    property UpdateRecordTypes;

    property UpdateSQL;
    property DeleteSQL;
    property InsertSQL;
    property RefreshSQL;
    property SelectSQL;
    property Filter;
    property FilterOptions;
    property CacheModelOptions;
    property DatabaseDisconnecting;
    property DatabaseDisconnected;
    property DatabaseFree;
    property OnUpdateError;
    property OnUpdateRecord;
    property AfterUpdateRecord;
    property TransactionEnding;
    property TransactionEnded;
    property TransactionFree;
    property AutoUpdateOptions;

    property Conditions;
  published
    (*
      * Published out of TDataset
    *)

    property Active stored DoStoreActive;
    property AutoCalcFields;
    property AfterCancel;
    property AfterClose;
    property AfterDelete;
    property AfterEdit;
    property AfterInsert;
    property AfterOpen;
    property AfterPost;
    property AfterScroll;
    property BeforeCancel;
    property BeforeClose;
    property BeforeDelete;
    property BeforeEdit;
    property BeforeInsert;
    property BeforeOpen;
    property BeforePost;
    property BeforeScroll;
    property OnCalcFields;
    property OnDeleteError;
    property OnEditError;
    property OnNewRecord;
    property OnPostError;

    property BeforeRefresh;
    property AfterRefresh;
    { TFIBCustomDataSet }
    property AllowedUpdateKinds;
    property Transaction;
    property Database;
    property BeforeFetchRecord;
    property AfterFetchRecord;
    property OnGetRecordError;
    property Options;
    property DetailConditions;

    property UpdateTransaction;
    property PrepareOptions;
    property FieldOriginRule;
    property AutoCommit;
    property OnFieldChange;
    property OnEnableControls;
    property OnDisableControls;
    property OnEndScroll;
    property OnFillClientBlob;
    property OnReadBlobField;
    property OnWriteBlobField;

{$IFNDEF NO_GUI}
    property SQLScreenCursor;
{$ENDIF}
    property SQLs;
    property RefreshTransactionKind;

    property BeforeStartTransaction;
    property AfterStartTransaction;
    property BeforeEndTransaction;
    property AfterEndTransaction;

    property BeforeStartUpdateTransaction;
    property AfterStartUpdateTransaction;
    property BeforeEndUpdateTransaction;
    property AfterEndUpdateTransaction;
    property DataSource read GetDataSource write SetDataSource;
    property Filtered;
    property OnFilterRecord;
    property StatementTimeout;
    property DefaultFormats;
    property OnLockError;
    property DataSet_ID;
    property Description;
    property Container;
    property OnAskRecordCount;
    property About;
    property OnApplyDefaultValue;
    property OnApplyFieldRepository;
    property OnLockSQLText;
{$IFDEF CSMonitor}
    property CSMonitorSupport;
{$ENDIF}
  end;

  // The stream returned by CreateBlobStream for the value of a BLOB or ARRAY field
  TFIBDSFieldStream = class(TStream)
  protected
    FModified: Boolean;
    FField: TField;
    FFieldStream: TFIBFieldStream;
    FOnBlobFieldRead: TFIBBlobFieldProcessingEvent;
    procedure DoCallBack(BlobSize: Integer; BytesProcessing: Integer; var Stop: Boolean);
  public
    constructor Create(AField: TField; AFieldStream: TFIBFieldStream; Mode: TBlobStreamMode);
    destructor Destroy; override;
    function Read(var Buffer; Count: LongInt): LongInt; override;
    function Seek(Offset: LongInt; Origin: Word): LongInt; override;
    procedure SetSize(NewSize: LongInt); override;
    function Write(const Buffer; Count: LongInt): LongInt; override;
  end;

  (*
    * Support routines
  *)
function RecordDataLength(n: Integer): Long;
function IsDBKeyField(Field: TObject): Boolean;
function LocateOptionsToExtLocateOptions(LocateOptions: TLocateOptions): TFIBExtLocateOptions;

procedure FilterOut(FromDS: TFIBCustomDataSet);
(* Clear the entire record cache, and do everything short of
  closing the data set--but don't delete anything, etc.. *)

procedure Sort(DataSet: TFIBCustomDataSet; aFields: array of const; Ordering: array of Boolean);

function FieldInArray(Field: TField; Arr: array of const): Boolean;

(*
  * More constants
*)
const
  DefaultFieldClasses: array [ftUnknown .. ftTypedBinary] of TFieldClass = (
    nil,                // ftUnknown
    TFIBStringField,    // ftString
    TFIBSmallIntField,  // ftSmallint
    TFIBIntegerField,   // ftInteger
    TWordField,         // ftWord
    TFIBBooleanField,   // ftBoolean
    TFIBFloatField,     // ftFloat
    TCurrencyField,     // ftCurrency
    TFIBBCDField,       // ftBCD
    TFIBDateField,      // ftDate
    TFIBTimeField,      // ftTime
    TFIBDateTimeField,  // ftDateTime
{$IFDEF SUPPORT_ARRAY_FIELD}
    TFIBArrayField,     // ftBytes
{$ELSE}
    TBytesField,        // ftBytes
{$ENDIF}
    TVarBytesField,     // ftVarBytes
    TAutoIncField,      // ftAutoInc
    TFIBBlobField,      // ftBlob
    TFIBMemoField,      // ftMemo
    TGraphicField,      // ftGraphic
    TFIBBlobField,      // ftFmtMemo
    TFIBBlobField,      // ftParadoxOle
    TFIBBlobField,      // ftDBaseOle
    TFIBBlobField       // ftTypedBinary
  );

const
  SNoAction = 'No Action';

type
  // Deprecated names of the types renamed in 8.0.0
{$IFDEF SUPPORT_ARRAY_FIELD}
  TOnBlobFieldProcessing = TFIBBlobFieldProcessingEvent deprecated 'Use TFIBBlobFieldProcessingEvent';
  TLockStatus = TFIBLockStatus deprecated 'Use TFIBLockStatus';
  TLockErrorEvent = TFIBLockErrorEvent deprecated 'Use TFIBLockErrorEvent';
  TCachRefreshKind = TFIBCacheRefreshKind deprecated 'Use TFIBCacheRefreshKind';
  TOnGetSQLTextProc = TFIBGetSQLTextEvent deprecated 'Use TFIBGetSQLTextEvent';
  TIncludeFieldsToSQL = TFIBIncludeFieldsToSQL deprecated 'Use TFIBIncludeFieldsToSQL';
  TFieldData = TFIBFieldData deprecated 'Use TFIBFieldData';
  TCachedUpdateStatus = TFIBCachedUpdateStatus deprecated 'Use TFIBCachedUpdateStatus';
  TRecordData = TFIBRecordData deprecated 'Use TFIBRecordData';
  PRecordData = PFIBRecordData deprecated 'Use PFIBRecordData';
  TSavedRecordData = TFIBSavedRecordData deprecated 'Use TFIBSavedRecordData';
  PSavedRecordData = PFIBSavedRecordData deprecated 'Use PFIBSavedRecordData';
  TUpdateKinds = TFIBUpdateKinds deprecated 'Use TFIBUpdateKinds';
  TOnFetchRecord = TFIBFetchRecordEvent deprecated 'Use TFIBFetchRecordEvent';
  TDispositionFieldType = TFIBDispositionFieldType deprecated 'Use TFIBDispositionFieldType';
  TExtLocateOption = TFIBExtLocateOption deprecated 'Use TFIBExtLocateOption';
  TExtLocateOptions = TFIBExtLocateOptions deprecated 'Use TFIBExtLocateOptions';
  TLocateKind = TFIBLocateKind deprecated 'Use TFIBLocateKind';
  TSortFieldInfo = TFIBSortFieldInfo deprecated 'Use TFIBSortFieldInfo';
  TTransactionKind = TFIBTransactionKind deprecated 'Use TFIBTransactionKind';
  TCompareFieldValues = TFIBCompareFieldValuesFunc deprecated 'Use TFIBCompareFieldValuesFunc';
  TRecordsPartition = TFIBRecordsPartition deprecated 'Use TFIBRecordsPartition';
  PRecordsPartition = PFIBRecordsPartition deprecated 'Use PFIBRecordsPartition';
  TCacheModelKind = TFIBCacheModelKind deprecated 'Use TFIBCacheModelKind';
  TCacheModelOptions = TFIBCacheModelOptions deprecated 'Use TFIBCacheModelOptions';
  TUpdateFieldStreams = TFIBUpdateFieldStreams deprecated 'Use TFIBUpdateFieldStreams';
  TOnFillClientBlob = TFIBFillClientBlobEvent deprecated 'Use TFIBFillClientBlobEvent';
  TDataSetRunStateValue = TFIBDataSetRunStateValue deprecated 'Use TFIBDataSetRunStateValue';
  TDataSetRunState = TFIBDataSetRunState deprecated 'Use TFIBDataSetRunState';
  TFilteredCacheInfo = TFIBFilteredCacheInfo deprecated 'Use TFIBFilteredCacheInfo';
{$ENDIF}
{$IFDEF SUPPORT_ARRAY_FIELD}
{$IFNDEF C23}
  EventInfo = TFIBDataEventInfo deprecated 'Use TFIBDataEventInfo';
{$ENDIF}
{$ENDIF}
{$IFDEF SUPPORT_ARRAY_FIELD}
  TFIBOrderExecUO = TFIBUpdateObjectExecuteOrder deprecated 'Use TFIBUpdateObjectExecuteOrder';
{$ENDIF}

implementation

uses
{$IFDEF C24}
  System.Types, // for inline funcs
{$ENDIF}
  SysConst, StrUtil, FIBConsts, FIBDataInfo, VariantRtn, IB_ErrorCodes,
  FIBCacheQueries, FIBTypes, FIBCharSets;

const
  DiffSizesRecData = SizeOf(TFIBRecordData) - SizeOf(TFIBSavedRecordData);
  LocateParamPrefix = 'LOCATE_';
  // rdFlags: a row ApplyUpdatesToDatabase wrote, waiting for CommitUpdatesToCache
  cfAppliedToDatabase = $08;

type
  THackField = class(TField);
  // SetTempState and RestoreState of any dataset
  TUnprotectedDataSet = class(TDataSet);

// Value of a field in the format of its dataset. TField.GetData/SetData(Pointer) are deprecated
// (XE3+): a FIBPlus dataset is called directly, its pointer methods are the implementation;
// another dataset goes through TValueBuffer. Size is the size of Buffer.
function ReadFieldData(Field: TField; Buffer: Pointer; Size: Integer): Boolean;
{$IFDEF C24}
var
  Data: TValueBuffer;
{$ENDIF}
begin
  if Field.DataSet is TFIBCustomDataSet then
    Result := TFIBCustomDataSet(Field.DataSet).GetFieldData(Field, Buffer)
  else
{$IFDEF C24}
    begin
      // GetData copies up to GetIOSize bytes while the field is validated
      SetLength(Data, Max(THackField(Field).GetIOSize, Size));
      Result := Field.GetData(Data);
      if Result then
        Move(Data[0], Buffer^, Size);
    end;
{$ELSE}
    Result := Field.GetData(Buffer);
{$ENDIF}
end;

// Size is the number of bytes of Buffer that hold the value, nil Buffer sets NULL
procedure WriteFieldData(Field: TField; Buffer: Pointer; Size: Integer);
{$IFDEF C24}
var
  Data: TValueBuffer;
{$ENDIF}
begin
  if Field.DataSet is TFIBCustomDataSet then
    TFIBCustomDataSet(Field.DataSet).SetFieldData(Field, Buffer)
  else
{$IFDEF C24}
    begin
      if Buffer <> nil then
        begin
          // zero filled: a string value ends with #0
          SetLength(Data, Max(Field.DataSize, Size) + 1);
          Move(Buffer^, Data[0], Size);
        end;
      Field.SetData(Data);
    end;
{$ELSE}
    Field.SetData(Buffer);
{$ENDIF}
end;

  // INT128, DECFLOAT(16) and DECFLOAT(34) values are cached in the server format
function CacheToDecimal(fi: PFIBFieldDescr; Data: Pointer): TFIBDecimal;
begin
  Result := FBDecimalFromRaw(fi^.fdDataType, fi^.fdDataScale, Data);
end;

function CacheToBcd(fi: PFIBFieldDescr; Data: Pointer; out Value: TBcd): Boolean;
begin
  Result := FBRawToBcd(fi^.fdDataType, fi^.fdDataScale, Data, Value);
end;

function IsTimeZoneField(fi: PFIBFieldDescr): Boolean;
begin
  Result := (fi^.fdDataType = SQL_TIME_TZ_EX) or (fi^.fdDataType = SQL_TIMESTAMP_TZ_EX);
end;

// Descriptor of a data field of the dataset, nil for calculated, lookup and unknown fields
function DataFieldDescr(DS: TFIBCustomDataSet; Field: TField): PFIBFieldDescr;
begin
  if (Field <> nil) and (Field.FieldKind = fkData) and (Field.FieldNo > 0) and (Field.FieldNo <= DS.FRecordFieldCount) then
    Result := DS.FFieldDescrList[Field.FieldNo - 1]
  else
    Result := nil;
end;

// Descriptor of a TIME/TIMESTAMP WITH TIME ZONE field, nil for other fields
function TimeZoneFieldDescr(DS: TFIBCustomDataSet; Field: TField): PFIBFieldDescr;
begin
  Result := DataFieldDescr(DS, Field);
  if (Result <> nil) and not IsTimeZoneField(Result) then
    Result := nil;
end;

// Local time of a TIME/TIMESTAMP WITH TIME ZONE cache value
function TimeZoneCacheToDateTime(fi: PFIBFieldDescr; Data: Pointer): TDateTime;
begin
  if fi^.fdDataType = SQL_TIME_TZ_EX then
    Result := TimeStampToDateTime(TimeStamp(DateDelta, FBTimeTZToMSecs(PISC_TIME_TZ_EX(Data)^)))
  else
    Result := TimeStampToDateTime
      (MSecsToTimeStamp(FBTimeStampTZToMSecs(PISC_TIMESTAMP_TZ_EX(Data)^)));
end;

// TIME/TIMESTAMP WITH TIME ZONE from the record cache to a parameter
procedure CacheToTimeZoneParam(Param: TFIBXSQLVAR; fi: PFIBFieldDescr; Data: Pointer);
var
  TimeTZ: TISC_TIME_TZ;
  TimeStampTZ: TISC_TIMESTAMP_TZ;
begin
  if fi^.fdDataType = SQL_TIME_TZ_EX then
    with PISC_TIME_TZ_EX(Data)^ do
      // assigned local time, the server resolves it in the time zone
      if ext_offset = FBUnresolvedOffset then
        Param.SetAsDateTimeTZ(FBTimeTZToMSecs(PISC_TIME_TZ_EX(Data)^) / MSecsPerDay, time_zone)
      else
        begin
          TimeTZ.utc_time := utc_time;
          TimeTZ.time_zone := time_zone;
          Param.SetAsTimeTZ(TimeTZ);
        end
  else
    with PISC_TIMESTAMP_TZ_EX(Data)^ do
      if ext_offset = FBUnresolvedOffset then
        Param.SetAsDateTimeTZ
        (TimeStampToDateTime(MSecsToTimeStamp(FBTimeStampTZToMSecs(PISC_TIMESTAMP_TZ_EX(Data)^))), time_zone)
      else
        begin
          TimeStampTZ.utc_timestamp := utc_timestamp;
          TimeStampTZ.time_zone := time_zone;
          Param.SetAsTimeStampTZ(TimeStampTZ);
        end;
end;

// Cache data of a TIME/TIMESTAMP WITH TIME ZONE field in the active record
function ActiveTimeZoneData(Field: TField; out fi: PFIBFieldDescr; out Data: Pointer): Boolean;
var
  DS: TFIBCustomDataSet;
  Buff: TRecordBuffer;
begin
  Result := false;
  if (Field = nil) or not(Field.DataSet is TFIBCustomDataSet) then
    Exit;
  DS := TFIBCustomDataSet(Field.DataSet);
  fi := TimeZoneFieldDescr(DS, Field);
  if fi = nil then
    Exit;
  Buff := DS.GetActiveBuf;
  if Buff = nil then
    Exit;
  Data := Buff + fi^.fdDataOfs;
  Result := True;
end;

// True if Param does not hold the time zone value of the cache,
// a value not resolved by the server yet is always reported as changed
function TimeZoneParamChanged(Param: TFIBXSQLVAR; fi: PFIBFieldDescr; Data: Pointer): Boolean;
begin
  Result := True;
  if fi^.fdDataType = SQL_TIME_TZ_EX then
    begin
      if (Param.SQLType = SQL_TIME_TZ) and (PISC_TIME_TZ_EX(Data)^.ext_offset <> FBUnresolvedOffset) then
        with PISC_TIME_TZ(Param.Data^.sqldata)^ do
          Result := (utc_time <> PISC_TIME_TZ_EX(Data)^.utc_time) or (time_zone <> PISC_TIME_TZ_EX(Data)^.time_zone);
    end
  else if (Param.SQLType = SQL_TIMESTAMP_TZ) and (PISC_TIMESTAMP_TZ_EX(Data)^.ext_offset <> FBUnresolvedOffset) then
    with PISC_TIMESTAMP_TZ(Param.Data^.sqldata)^ do
      Result := (utc_timestamp.timestamp_date <> PISC_TIMESTAMP_TZ_EX(Data)^.utc_timestamp.timestamp_date) or
        (utc_timestamp.timestamp_time <> PISC_TIMESTAMP_TZ_EX(Data)^.utc_timestamp.timestamp_time) or
        (time_zone <> PISC_TIMESTAMP_TZ_EX(Data)^.time_zone);
end;

function IsSysField(const FieldName: string): Boolean;
begin
  Result := false;
  if (Length(FieldName) > 4) then
    if (FieldName[1] = 'R') and (FieldName[2] = 'D') and (FieldName[3] = 'B') and (FieldName[4] = '$') then
      Result := True;
end;

function IsDBKeyField(Field: TObject): Boolean;
begin
  Result := ((Field is TFIBStringField) and (TFIBStringField(Field).IsDBKey)) or
    ((Field is TFieldDef) and (TFieldDef(Field).DataType = ftString) and (TFieldDef(Field).Name = 'DB_KEY'))
end;

(*
  * TFIBStringField - implementation
*)

destructor TFIBStringField.Destroy;
begin
  if Assigned(FReservedBuffer) then
    FreeMem(FReservedBuffer);
  if FDataSet is TFIBCustomDataSet then
    TFIBCustomDataSet(FDataSet).FBeforeCloseEvents.Remove(UnPrepare);

  inherited;
end;

class procedure TFIBStringField.CheckTypeSize(Value: Integer);
begin
  (*
    * Just don't check. Any string size is valid.
  *)
end;

procedure TFIBStringField.Prepare;
var
  F: TFIBXSQLVAR;
begin
  if DataSet is TFIBCustomDataSet then
    with TFIBCustomDataSet(DataSet) do
      if QSelect.SQL.Count > 0 then
        begin
          if not QSelect.Prepared then
            QSelect.Prepare;
          F := QSelect.FindField(Self.FieldName);
          if F <> nil then
            begin
              // the collation is in the high byte of the subtype
              FCollateNumber := Byte(Hi(Word(F.SqlSubType)));
              FCharacterSetName := F.CharacterSet;
            end
          else
            begin
              FCollateNumber := 0;
              FCharacterSetName := UnknownStr;
            end
        end;
  FIsDBKey := IsDBKey;
  FPrepared := True;
end;

function TFIBStringField.CodePage: Word;
begin
  // calculated and lookup: system code page, as TStringField
  if (FieldKind = fkData) and (DataSet is TFIBCustomDataSet) then
    Result := TFIBCustomDataSet(DataSet).StringFieldCodePage(Self)
  else
    Result := FIBCodePageSystem;
end;

procedure TFIBStringField.UnPrepare(Sender: TObject);
begin
  FPrepared := false;
end;

procedure TFIBStringField.SetDataSet(ADataSet: TDataSet);
begin
  inherited SetDataSet(ADataSet);
  if DataSet is TFIBCustomDataSet then
    TFIBCustomDataSet(DataSet).FBeforeCloseEvents.Remove(UnPrepare);

  if Assigned(ADataSet) and (ADataSet is TFIBCustomDataSet) then
    begin
      FEmptyStrToNull := psSetEmptyStrToNull in TFIBCustomDataSet(ADataSet).FPrepareOptions;
      TFIBCustomDataSet(ADataSet).FBeforeCloseEvents.Add(UnPrepare);
      FDataSet := ADataSet;
    end;
end;

function TFIBStringField.GetAsDB_KEY: string;
var
  i: Integer;
  p: TFIBDataBuffer;
begin
  if not GetDataToReserveBuffer then
    begin
      Result := '';
    end
  else
    for i := 0 to (Size div 4) - 1 do
      begin
        p := FReservedBuffer;
        Inc(p, i * 4);
        Result := Result + Format('%-8.8x', [PInteger(p)^]);
      end;
end;

function TFIBStringField.IsDBKey: Boolean;
var
  CustomDataSet: TFIBCustomDataSet;
begin
  Result := False;
  if (FieldKind = fkData) and (DataSet is TFIBCustomDataSet) then
    begin
      CustomDataSet := TFIBCustomDataSet(DataSet);
      if Assigned(CustomDataSet.FFieldDescrList) and (CustomDataSet.FFieldDescrList.Capacity > 0) then
        Result := CustomDataSet.FFieldDescrList[FieldNo - 1]^.fdIsDBKey;
    end;
end;

function TFIBStringField.SqlSubType: Integer;
var
  fi: PFIBFieldDescr;
begin
  if (FieldKind <> fkData) or not (DataSet is TFIBCustomDataSet) then
    Result := -1
  else
    begin
      fi := TFIBCustomDataSet(DataSet).FFieldDescrList[FieldNo - 1];
      Result := fi.fdSubType;
    end;
end;

function TFIBStringField.CharacterSet: string;
begin
  if FieldKind <> fkData then
    Result := UnknownStr
  else
    begin
      if not FPrepared then
        Prepare;
      Result := FCharacterSetName;
    end;
end;

function TFIBStringField.GetDataToReserveBuffer: Boolean;
begin
  if DataSet.Active then
    begin
      if not FPrepared then
        Prepare;
      if not Assigned(FReservedBuffer) then
        begin
          GetMem(FReservedBuffer, DataSize);
          FReservedBuffer[Size] := ZeroData;
        end;
      Result := ReadFieldData(Self, FReservedBuffer, DataSize)
    end
  else
    Result := false
end;

function TFIBStringField.InternalGetAsString(var IsNull: Boolean): string;
begin
  IsNull := false;
  if FIsDBKey then
    begin
      Result := GetAsDB_KEY;
      Exit;
    end
  else if GetDataToReserveBuffer then
    begin
      if (FReservedBuffer^ = ZeroData) then
        Result := ''
      else
        Result := DecodeString(PAnsiChar(FReservedBuffer), Length(PAnsiChar(FReservedBuffer)), CodePage);
    end
  else
    begin
      IsNull := True;
      Result := '';
    end;
end;

function TFIBStringField.GetAsString: string;
var
  IsNull: Boolean;
begin
  Result := InternalGetAsString(IsNull);
end;

function TFIBStringField.GetAsVariant: Variant;
var
  IsNull: Boolean;
begin
  Result := InternalGetAsString(IsNull);
  if IsNull then
    Result := Null
end;

function TFIBStringField.GetAsNativeData: FIBByteString;
begin
  // another dataset has no native format: the stored bytes
  if not (DataSet is TFIBCustomDataSet) then
    Exit(FIBByteString(inherited GetAsAnsiString));
  Include(TFIBCustomDataSet(DataSet).FRunState, drsInFieldAsData);
  try
    if not GetDataToReserveBuffer then
      Result := ''
    else
      begin
        SetLength(Result, FValueLength);
        Move(FReservedBuffer^, Result[1], FValueLength)
      end;
  finally
    Exclude(TFIBCustomDataSet(DataSet).FRunState, drsInFieldAsData);
  end
end;

function EncodeFieldValue(Field: TField; const Value: string; CodePage: Word): FIBByteString;
var
  Database: TFIBDatabase;
begin
  if Field.DataSet is TFIBCustomDataSet then
    Database := TFIBCustomDataSet(Field.DataSet).Database
  else
    Database := nil;
  Result := EncodeValue(Database, Field.DataSet, Field.FieldName, Value, CodePage);
end;

const
  EmptyStrBuffer: PAnsiChar = #0;

procedure TFIBStringField.SetAsNativeData(const Value: FIBByteString);
begin
  if FieldKind <> fkData then
    raise Exception.Create('Method TFIBStringField.SetAsNativeData:' + sLineBreak +
      'DataSet ' + CmpFullName(Self) + ' field "' + FieldName +
      '" is not data field');
  if DataSet is TFIBCustomDataSet then
    Include(TFIBCustomDataSet(DataSet).FRunState, drsInFieldAsData);
  try
    FValueLength := Length(Value);
    if FValueLength > 0 then
      begin
        WriteFieldData(Self, @Value[1], FValueLength)
      end
    else
      WriteFieldData(Self, EmptyStrBuffer, 1);
  finally
    if DataSet is TFIBCustomDataSet then
      Exclude(TFIBCustomDataSet(DataSet).FRunState, drsInFieldAsData);
  end
end;

procedure TFIBStringField.SetSize(Value: Integer);
begin
  inherited SetSize(Value);
  FreeMem(FReservedBuffer);
  FReservedBuffer := nil;
end;

{$IFDEF UNICODE_TO_STRING_FIELDS}
function TFIBStringField.GetDataSize: Integer;
begin
  Result := inherited GetDataSize;
  if (FieldKind = fkData) and (DataSet is TFIBCustomDataSet) and
    TFIBCustomDataSet(DataSet).Database.NeedUnicodeFieldTranslation(Byte(SqlSubType)) then
    Result := (Result - 1) * TFIBCustomDataSet(DataSet).Database.BytesInUnicodeChar
      (Byte(SqlSubType)) + 1

end;
{$ENDIF}

procedure TFIBStringField.Clear;
begin
  WriteFieldData(Self, nil, 0);
end;

procedure TFIBStringField.SetAsString(const Value: string);

  procedure InternalSetAsString(const AnsiValue: AnsiString);
  begin
    FValueLength := Length(AnsiValue);
    if FValueLength > 0 then
      begin
        WriteFieldData(Self, @AnsiValue[1], FValueLength)
      end
    else
      WriteFieldData(Self, EmptyStrBuffer, 1);
  end;

var
  TempStr: string;
  Count, Excess: Integer;
  Bytes: FIBByteString;
begin
  FInSetAsString := True;
  try
    if FieldKind = fkData then
      begin
        // 2026-12-30: Ertan
        // A surrogate pair occupies two UTF-16 units but one UTF8 field character.
        Count := Length(Value);
        if Count > Size then
          if CodePage = FIBCodePageUTF8 then
            Count := CharToElementLen(Value, Size)
          else
            Count := Size;
        repeat
          if (Count > 0) and (Count < Length(Value)) and (Value[Count] >= #$D800) and (Value[Count] <= #$DBFF) then
            Dec(Count);
          Bytes := EncodeFieldValue(Self, Copy(Value, 1, Count), CodePage);
          Excess := Length(Bytes) - (DataSize - 1);
          if Excess <= 0 then
            Break;
          Dec(Count, (Excess + 1) div 2);
        until False;
        InternalSetAsString(Bytes);
      end
    else
      begin
        TempStr := Value;
        if Length(Value) > Size then
          SetLength(TempStr, Size);
        InternalSetAsString(AnsiString(TempStr));
      end;
  finally
    FInSetAsString := false;
  end;
end;

function TFIBStringField.GetAsAnsiString: AnsiString;
begin
  Result := inherited GetAsAnsiString;
  if FieldKind = fkData then
    SetStringCodePage(RawByteString(Result), CodePage);
end;

procedure TFIBStringField.SetAsAnsiString(const Value: AnsiString);
var
  CP: Word;
begin
  CP := CodePage;
  // another code page is converted; NONE and OCTETS are stored raw
  if (CP <> FIBCodePageSystem) and (StringCodePage(Value) <> CP) then
    SetAsString(string(Value))
  else
    inherited SetAsAnsiString(Value);
end;

function TFIBWideStringField.GetDataSize: Integer;
begin
  // another dataset stores UTF-16, as for TWideStringField
  if Assigned(DataSet) and not (DataSet is TFIBCustomDataSet) then
    Result := inherited GetDataSize
  else if FieldKind in [fkCalculated, fkLookup] then
    Result := (Size * 3) + 1
  else
    // a byte of the column gives at most one UTF-16 unit; one more for the terminator
    Result := (ServerSize + 1) * SizeOf(WideChar);
end;

function TFIBWideStringField.ServerSize: Integer;
begin
  if not FPrepared then
    Prepare;
  Result := FServerSize;
end;

function TFIBWideStringField.GetDataToReserveBuffer: Boolean;
begin
  if DataSet.Active then
    begin
      if not FPrepared then
        Prepare;
      if not Assigned(FReservedBuffer) then
        begin
          GetMem(FReservedBuffer, DataSize);
          FReservedBuffer[Size] := ZeroData;
        end;
      Result := ReadFieldData(Self, FReservedBuffer, DataSize)
    end
  else
    Result := false
end;

function TFIBWideStringField.GetAsString: string;
begin
  if (FieldKind <> fkData) or not (DataSet is TFIBCustomDataSet) then
    begin
      Result := inherited;
      Exit;
    end;
  if GetDataToReserveBuffer then
    Result := PWideChar(FReservedBuffer)
  else
    Result := '';
end;

function TFIBWideStringField.GetAsWideString: UnicodeString;
begin
  if (FieldKind <> fkData) or not (DataSet is TFIBCustomDataSet) then
    Result := inherited GetAsWideString
  else
    Result := GetAsString;
end;

function TFIBWideStringField.GetAsVariant: Variant;
begin
  if (FieldKind <> fkData) or not (DataSet is TFIBCustomDataSet) then
    Result := inherited GetAsVariant
  else if GetDataToReserveBuffer then
    Result := string(PWideChar(FReservedBuffer))
  else
    Result := Null;
end;

function TFIBWideStringField.GetAsNativeData: FIBByteString;
begin
  // another dataset has no native format: UTF-8
  if not (DataSet is TFIBCustomDataSet) then
    Exit(FIBByteString(UTF8Encode(AsString)));
  Include(TFIBCustomDataSet(DataSet).FRunState, drsInFieldAsData);
  try
    if not GetDataToReserveBuffer then
      Result := ''
    else
      begin
        SetLength(Result, FValueLength);
        Move(FReservedBuffer^, Result[1], FValueLength)
      end;
  finally
    Exclude(TFIBCustomDataSet(DataSet).FRunState, drsInFieldAsData);
  end
end;

procedure TFIBWideStringField.SetAsNativeData(const Value: FIBByteString);
begin
  if FieldKind <> fkData then
    raise Exception.Create('Method TFIBWideStringField.SetAsNativeData:' + sLineBreak +
      'DataSet ' + CmpFullName(Self) + ' field "' + FieldName +
      '" is not data field');
  if not (DataSet is TFIBCustomDataSet) then
    begin
      AsString := UTF8ToString(Value);
      Exit;
    end;
  Include(TFIBCustomDataSet(DataSet).FRunState, drsInFieldAsData);
  try
    FValueLength := Length(Value);
    if FValueLength > 0 then
      WriteFieldData(Self, @Value[1], FValueLength)
    else
      WriteFieldData(Self, EmptyStrBuffer, 1);
  finally
    Exclude(TFIBCustomDataSet(DataSet).FRunState, drsInFieldAsData);
  end
end;

constructor TFIBWideStringField.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FSqlSubType := -1;
end;

destructor TFIBWideStringField.Destroy;
begin
  if FDataSet is TFIBCustomDataSet then
    TFIBCustomDataSet(FDataSet).FBeforeCloseEvents.Remove(UnPrepare);

  if Assigned(FReservedBuffer) then
    FreeMem(FReservedBuffer);

  inherited;
end;

procedure TFIBWideStringField.SetDataSet(ADataSet: TDataSet);
begin
  inherited SetDataSet(ADataSet);
  if DataSet is TFIBCustomDataSet then
    TFIBCustomDataSet(DataSet).FBeforeCloseEvents.Remove(UnPrepare);

  if Assigned(ADataSet) and (ADataSet is TFIBCustomDataSet) then
    begin
      FEmptyStrToNull := psSetEmptyStrToNull in TFIBCustomDataSet(ADataSet).FPrepareOptions;
      TFIBCustomDataSet(ADataSet).FBeforeCloseEvents.Add(UnPrepare);
    end;
  FDataSet := ADataSet;
end;

procedure TFIBWideStringField.CopyData(Source, Dest: Pointer);
var
  s: string;
  L: Integer;
begin
  // Call when Field Validate
  if DataSet is TFIBCustomDataSet then
    s := DecodeString(PAnsiChar(Source), Length(PAnsiChar(Source)),
      TFIBCustomDataSet(DataSet).StringFieldCodePage(Self))
  else
    s := UTF8ToString(PAnsiChar(Source));
  // Dest has DataSize bytes, the UTF8 source can hold more characters
  L := Length(s);
  if L > DataSize div SizeOf(Char) - 1 then
    L := DataSize div SizeOf(Char) - 1;
  if L > 0 then
    Move(PChar(s)^, Dest^, L * SizeOf(Char))
  else
    L := 0;
  PChar(Dest)[L] := #0;
end;

procedure TFIBWideStringField.Prepare;
var
  F: TFIBXSQLVAR;
begin
  // the column can be larger than at the last open
  FreeMem(FReservedBuffer);
  FReservedBuffer := nil;
  if DataSet is TFIBCustomDataSet then
    with TFIBCustomDataSet(DataSet) do
      begin
        if not QSelect.Prepared then
          QSelect.Prepare;
        F := QSelect[Self.FieldName];
        if F <> nil then
          begin
            FSqlSubType := F.SqlSubType;
            // the collation is in the high byte of the subtype
            FCollateNumber := Byte(Hi(Word(F.SqlSubType)));
            FCharacterSetName := F.CharacterSet;
            FServerSize := F.Size;
          end
        else
          begin
            FSqlSubType := -1;
            FServerSize := Size * 3;
            FCollateNumber := 0;
            FCharacterSetName := UnknownStr;
          end;

      end;

  FPrepared := True;
end;

procedure TFIBWideStringField.UnPrepare(Sender: TObject);
begin
  FPrepared := false;
end;

procedure TFIBWideStringField.Clear;
begin
  WriteFieldData(Self, nil, 0);
end;

function TFIBWideStringField.CharacterSet: string;
begin
  if FieldKind <> fkData then
    Result := UnknownStr
  else
    begin
      if not FPrepared then
        Prepare;
      Result := FCharacterSetName;
    end;
end;

function TFIBWideStringField.SqlSubType: Integer;
var
  fi: PFIBFieldDescr;
begin
  if (FieldKind <> fkData) or not (DataSet is TFIBCustomDataSet) then
    Result := -1
  else
    begin
      fi := TFIBCustomDataSet(DataSet).FFieldDescrList[FieldNo - 1];
      Result := fi.fdSubType;
    end;
end;

function TFIBWideStringField.CollateNumber: Byte;
begin
  if FieldKind <> fkData then
    Result := 0
  else
    begin
      if not FPrepared then
        Prepare;
      Result := FCollateNumber;
    end;
end;

(*
  * TFIBLargeIntField - implementation
*)

function TFIBLargeIntField.GetOldAsInt64: Int64;
var
  SaveState: TDataSetState;
begin
  if FieldKind in [fkData, fkInternalCalc] then
    begin
      SaveState := DataSet.State;
      TUnprotectedDataSet(DataSet).SetTempState(dsOldValue);
      try
        Result := AsLargeInt;
      finally
        TUnprotectedDataSet(DataSet).RestoreState(SaveState);
      end;
    end
  else
    Result := 0;
end;

procedure TFIBLargeIntField.SetVarValue(const Value: Variant);
begin
  if VarIsNull(Value) or VarIsEmpty(Value) then
    Clear
  else
    SetAsLargeInt(Value);
end;

(*
  * TFIBFMTBCDField - implementation
*)

// The field descriptor of a DECFLOAT data field of a FIBPlus dataset, nil for other fields
function DecFloatFieldDescr(Field: TField): PFIBFieldDescr;
begin
  Result := nil;
  if not(Field.DataSet is TFIBCustomDataSet) then
    Exit;
  Result := DataFieldDescr(TFIBCustomDataSet(Field.DataSet), Field);
  if (Result <> nil) and (Result^.fdDataType <> SQL_DEC16) and (Result^.fdDataType <> SQL_DEC34) then
    Result := nil;
end;

type
  // State of the dataset while a DECFLOAT field reads its value, see BeginDecFloatRead
  TDecFloatRead = record
    DS: TFIBCustomDataSet;
    fi: PFIBFieldDescr;
    SaveField: TField;
    SaveReturned: Boolean;
  end;

  TDecFloatReadResult = (drNotDecFloat, drNull, drBcd, drSpecial);

  // Until EndDecFloatRead GetFieldData does not raise a conversion error for a DECFLOAT
  // value of Field which TBcd can not hold (NaN, Infinity, more than 64 digits):
  // it keeps the value in the server format and reports no data.
  // Returns False for fields which are not DECFLOAT fields of a FIBPlus dataset
  // (INT128 always fits TBcd).
function BeginDecFloatRead(Field: TField; out R: TDecFloatRead): Boolean;
begin
  R.fi := DecFloatFieldDescr(Field);
  Result := R.fi <> nil;
  if not Result then
    Exit;
  R.DS := TFIBCustomDataSet(Field.DataSet);
  R.SaveField := R.DS.FRawDecimalField;
  R.SaveReturned := R.DS.FRawDecimalReturned;
  R.DS.FRawDecimalField := Field;
  R.DS.FRawDecimalReturned := false;
end;

// True if GetFieldData met a value which TBcd can not hold, returned in Value
function EndDecFloatRead(var R: TDecFloatRead; out Value: TFIBDecimal): Boolean;
begin
  Result := R.DS.FRawDecimalReturned;
  R.DS.FRawDecimalField := R.SaveField;
  R.DS.FRawDecimalReturned := R.SaveReturned;
  if Result then
    Value := CacheToDecimal(R.fi, @R.DS.FRawDecimalData);
end;

// Reads the value of a DECFLOAT field once, as TBcd or as a special value
function ReadDecFloat(Field: TField; out Bcd: TBcd; out Special: TFIBDecimal): TDecFloatReadResult;
var
  R: TDecFloatRead;
  HasData: Boolean;
begin
  Result := drNotDecFloat;
  if not BeginDecFloatRead(Field, R) then
    Exit;
  try
    // a value being validated is returned as TBcd
    HasData := R.DS.GetFieldData(Field, Pointer(@Bcd));
  finally
    if EndDecFloatRead(R, Special) then
      Result := drSpecial;
  end;
  if Result <> drSpecial then
    if HasData then
      Result := drBcd
    else
      Result := drNull;
end;

// The results of the inherited methods, without a second read of the value

function TFIBFMTBCDField.GetAsFloat: Double;
var
  BcdValue: TBcd;
  DecimalValue: TFIBDecimal;
begin
  case ReadDecFloat(Self, BcdValue, DecimalValue) of
    drBcd: Result := BcdToDouble(BcdValue);
    drSpecial: Result := FBDecimalToDouble(DecimalValue);
    drNull: Result := 0;
    else
      Result := inherited GetAsFloat;
  end;
end;

function TFIBFMTBCDField.GetAsString: string;
var
  BcdValue: TBcd;
  DecimalValue: TFIBDecimal;
begin
  case ReadDecFloat(Self, BcdValue, DecimalValue) of
    drBcd: Result := BcdToStr(BcdValue);
    drSpecial: Result := FBDecimalToStr(DecimalValue, LocalDecimalSeparator);
    drNull: Result := '';
    else
      Result := inherited GetAsString;
  end;
end;

function TFIBFMTBCDField.GetAsVariant: Variant;
var
  BcdValue: TBcd;
  DecimalValue: TFIBDecimal;
begin
  // like TFIBXSQLVAR.AsVariant and TFIBCustomDataSet.RecordFieldValue
  case ReadDecFloat(Self, BcdValue, DecimalValue) of
    drBcd: VarFMTBcdCreate(Result, BcdValue);
    drSpecial: Result := FBDecimalToDouble(DecimalValue);
    drNull: Result := Null;
    else
      Result := inherited GetAsVariant;
  end;
end;

procedure TFIBFMTBCDField.GetText(var Text: string; DisplayText: Boolean);
var
  R: TDecFloatRead;
  DecimalValue: TFIBDecimal;
  Special: Boolean;
begin
  if not BeginDecFloatRead(Self, R) then
    begin
      inherited GetText(Text, DisplayText);
      Exit;
    end;
  // the formatting of the inherited method, a special value is read as no data
  try
    inherited GetText(Text, DisplayText);
  finally
    Special := EndDecFloatRead(R, DecimalValue);
  end;
  if Special then
    Text := FBDecimalToStr(DecimalValue, LocalDecimalSeparator);
end;

procedure TFIBFMTBCDField.SetAsFloat(Value: Double);
var
  BcdValue: TBcd;
begin
  // DECFLOAT has a floating scale, so the value is not rounded to Size.
  // Like TFIBXSQLVAR.AsDouble, the shortest decimal representation keeps
  // all digits of the Double (DoubleToBcd keeps 15 digits only).
  if DecFloatFieldDescr(Self) <> nil then
    begin
      // NaN, Infinity and values out of TBcd range
      if not FBDecimalToBcd(DoubleToFBDecimal(Value), BcdValue) then
        FIBError(feInvalidDataConversion, [nil]);
      SetAsBCD(BcdValue);
    end
  else
    inherited SetAsFloat(Value);
end;

(*
  * TFIBIntegerField - implementation
*)

constructor TFIBIntegerField.Create(AOwner: TComponent); // override;
begin
  inherited Create(AOwner);
end;

function TFIBIntegerField.GetAsBoolean: Boolean;
begin
  Result := AsInteger <> 0
end;

procedure TFIBIntegerField.SetAsBoolean(Value: Boolean);
begin
  if Value then
    AsInteger := 1
  else
    AsInteger := 0
end;

procedure TFIBIntegerField.Clear;
begin
  WriteFieldData(Self, nil, 0);
end;

(*
  * TFIBTimeField - implementation
*)

procedure TFIBTimeField.GetText(var Text: string; DisplayText: Boolean);
var
  Data: Integer;
begin
  inherited GetText(Text, DisplayText);
  if FShowMsec then
    begin
      // OnValidate of another dataset reads its buffer as a TDateTime
      if not (DataSet is TFIBCustomDataSet) then
        begin
          Data := DateTimeToTimeStamp(AsDateTime).Time mod 1000;
          if Data > 0 then
            Text := Text + Format('.%.3d', [Data])
        end
      else if ReadFieldData(Self, @Data, SizeOf(Data)) then
        begin
          Data := Data mod 1000;
          if Data > 0 then
            Text := Text + Format('.%.3d', [Data])
        end
    end;
end;

(*
  * TFIBDateTimeField - implementation
*)

procedure TFIBDateTimeField.GetText(var Text: string; DisplayText: Boolean);
var
  ts: TTimeStamp;
begin
  inherited GetText(Text, DisplayText);
  if FShowMsec then
    begin
      // a null value gives a zero time stamp
      ts := GetAsTimeStamp;
      ts.Time := ts.Time mod 1000;
      if ts.Time > 0 then
        Text := Text + Format('.%.3d', [ts.Time])
    end;
end;

function TFIBDateTimeField.GetAsTimeStamp: TTimeStamp;
var
  Data: Double;
begin
  // a dataset that is not FIBPlus stores a TDateTime
  if not (DataSet is TFIBCustomDataSet) then
    begin
      if IsNull then
        begin
          Result.Time := 0;
          Result.Date := 0;
        end
      else
        Result := DateTimeToTimeStamp(AsDateTime);
    end
  else if ReadFieldData(Self, @Data, SizeOf(Data)) then
    Result := MSecsToTimeStamp(Data)
  else
    begin
      Result.Time := 0;
      Result.Date := 0;
    end;
end;

procedure TFIBDateTimeField.SetAsTimeStamp(const Value: TTimeStamp);
var
  Data: Double;
begin
  if not (DataSet is TFIBCustomDataSet) then
    AsDateTime := TimeStampToDateTime(Value)
  else
    begin
      Data := TimeStampToMSecs(Value);
      WriteFieldData(Self, @Data, SizeOf(Data))
    end;
end;

(*
  * TFIBBlobField - implementation
*)

// Blob and array IDs exist only in a FIBPlus dataset
procedure CheckFIBDataSet(Field: TField; const Member: string);
begin
  if not (Field.DataSet is TFIBCustomDataSet) then
    DatabaseErrorFmt(SFieldNeedsFIBDataSet, [Member], Field);
end;

function TFIBBlobField.GetAsVariant: Variant;
begin
  if IsNull then
    Result := Null
  else
    Result := inherited GetAsVariant;
end;

function TFIBBlobField.GetBlobInfo: TFIBBlobInfo;
var
  DB: TFIBDatabase;
  TR: TFIBTransaction;
  ForceTR: Boolean;
  BlobID: TISC_QUAD;
  Success: Boolean;
  fs: TStream;
begin
  CheckFIBDataSet(Self, 'GetBlobInfo');
  if IsNull then
    begin
      FillChar(Result, SizeOf(Result), 0);
      Exit;
    end;
  Include(TFIBDataSet(DataSet).FRunState, drsGetBlobStream);
  try
    fs := TFIBDataSet(DataSet).CreateBlobStream(Self, bmRead)
  finally
    Exclude(TFIBDataSet(DataSet).FRunState, drsGetBlobStream);
  end;

  if fs = nil then
    begin
      DB := TFIBDataSet(DataSet).Database;
      TR := TFIBDataSet(DataSet).UpdateTransaction;
      if not TR.Active then
        TR := TFIBDataSet(DataSet).Transaction;
      if not TR.Active then
        begin
          ForceTR := True;
          TR := CreateInternalTransaction(DB, True, Self);
          TR.StartTransaction
        end
      else
        ForceTR := false;
      BlobID := GetBlobId;
      Result := GetBlobInfoRec(DB, TR, BlobID, Success);
      if ForceTR then
        TR.Free;
    end
  else
    begin
      Result.NumSegments := TFIBBlobStream(fs).BlobNumSegments;
      Result.BlobType := TFIBBlobStream(fs).BlobType;
      Result.MaxSegmentSize := TFIBBlobStream(fs).BlobMaxSegmentSize;
      Result.TotalSize := TFIBBlobStream(fs).BlobSize;
    end
end;

function TFIBBlobField.GetBlobId: TISC_QUAD;
var
  ValueBuffer: PAnsiChar;
begin
  CheckFIBDataSet(Self, 'Blob_ID');
  GetMem(ValueBuffer, SizeOf(TISC_QUAD));
  try
    ReadFieldData(Self, ValueBuffer, SizeOf(TISC_QUAD));
    Result := PISC_QUAD(ValueBuffer)^;
  finally
    FreeMem(ValueBuffer)
  end;
end;

function TFIBBlobField.GetIsNull: Boolean;
begin
  if FIsClientCalcField then
    Result := BlobSize = 0
  else
    Result := inherited GetIsNull;
end;

{$IFDEF C24}
procedure TFIBMemoField.SetAsAnsiString(const Value: AnsiString);
begin
{$IFDEF C32}
  SetData(TValueBuffer(Value), Length(Value));
{$ELSE}
  SetData(Pointer(Value), Length(Value));
{$ENDIF}
end;
{$ENDIF}

function TFIBMemoField.BlobCodePage: Word;
begin
  if DataSet is TFIBCustomDataSet then
    Result := TFIBCustomDataSet(DataSet).BlobFieldCodePage(Self)
  else
    Result := FIBCodePageSystem;
  // psSupportUnicodeBlobs, for servers that send the column bytes
  if (Result = FIBCodePageSystem) and (FCharSetID > 0) and (FCharSetID < 256) and (DataSet is TFIBCustomDataSet) and
    Assigned(TFIBCustomDataSet(DataSet).Database) and
    (FCharSetID in TFIBCustomDataSet(DataSet).Database.UnicodeCharSets) then
    Result := FIBCodePageUTF8;
end;

function TFIBMemoField.GetAsString: string;
begin
  Result := DecodeString(inherited GetAsAnsiString, BlobCodePage);
end;

function TFIBMemoField.GetAsVariant: Variant;
begin
  if IsNull then
    Result := Null
  else if BlobCodePage <> FIBCodePageSystem then
    Result := GetAsWideString
  else
    Result := inherited GetAsVariant;
end;

procedure TFIBMemoField.SetAsVariant(const Value: Variant);
begin
  if BlobCodePage <> FIBCodePageSystem then
  begin
    if VarIsNull(Value) then
      Clear
    else
      SetAsWideString(Value)
  end
  else
    inherited SetAsVariant(Value)
end;

procedure TFIBMemoField.SetAsString(const Value: string);
var
  CodePage: Word;
begin
  CodePage := BlobCodePage;
  // calculated and lookup fields as TMemoField
  if (CodePage = FIBCodePageSystem) and ((FieldKind <> fkData) or not (DataSet is TFIBCustomDataSet)) then
    inherited SetAsString(Value)
  else
    SetAsAnsiString(EncodeFieldValue(Self, Value, CodePage));
end;

function TFIBMemoField.GetBlobId: TISC_QUAD;
var
  ValueBuffer: PAnsiChar;
begin
  CheckFIBDataSet(Self, 'Blob_ID');
  GetMem(ValueBuffer, SizeOf(TISC_QUAD));
  try
    ReadFieldData(Self, ValueBuffer, SizeOf(TISC_QUAD));
    Result := PISC_QUAD(ValueBuffer)^;
  finally
    FreeMem(ValueBuffer)
  end;
end;

procedure TFIBMemoField.InternalSetCharSet(aValue: Integer); // Internal use
begin
  FCharSetID := aValue
end;

function TFIBMemoField.GetBlobInfo: TFIBBlobInfo;
var
  DB: TFIBDatabase;
  TR: TFIBTransaction;
  ForceTR: Boolean;
  BlobID: TISC_QUAD;
  Success: Boolean;
  fs: TStream;
begin
  CheckFIBDataSet(Self, 'GetBlobInfo');
  if IsNull then
    begin
      FillChar(Result, SizeOf(Result), 0);
      Exit;
    end;
  Include(TFIBDataSet(DataSet).FRunState, drsGetBlobStream);
  try
    fs := TFIBDataSet(DataSet).CreateBlobStream(Self, bmRead)
  finally
    Exclude(TFIBDataSet(DataSet).FRunState, drsGetBlobStream);
  end;

  if fs = nil then
    begin
      DB := TFIBDataSet(DataSet).Database;
      TR := TFIBDataSet(DataSet).UpdateTransaction;
      if not TR.Active then
        TR := TFIBDataSet(DataSet).Transaction;
      if not TR.Active then
        begin
          ForceTR := True;
          TR := CreateInternalTransaction(DB, True, Self);
          TR.StartTransaction
        end
      else
        ForceTR := false;
      BlobID := GetBlobId;
      Result := GetBlobInfoRec(DB, TR, BlobID, Success);
      if ForceTR then
        TR.Free;
    end
  else
    begin
      Result.NumSegments := TFIBBlobStream(fs).BlobNumSegments;
      Result.BlobType := TFIBBlobStream(fs).BlobType;
      Result.MaxSegmentSize := TFIBBlobStream(fs).BlobMaxSegmentSize;
      Result.TotalSize := TFIBBlobStream(fs).BlobSize;
    end
end;

function TFIBMemoField.GetAsAnsiString: AnsiString;
begin
  Result := inherited GetAsAnsiString;
  SetStringCodePage(RawByteString(Result), BlobCodePage);
end;

function TFIBMemoField.GetAsWideString: UnicodeString;
begin
  Result := DecodeString(inherited GetAsAnsiString, BlobCodePage);
end;

procedure TFIBMemoField.SetAsWideString(const aValue: UnicodeString);
begin
  SetAsString(aValue);
end;

(*
  * TFIBSmallIntField - implementation
*)

function TFIBSmallIntField.GetAsBoolean: Boolean;
begin
  Result := AsInteger <> 0
end;

procedure TFIBSmallIntField.SetAsBoolean(Value: Boolean);
begin
  if Value then
    AsInteger := 1
  else
    AsInteger := 0
end;

constructor TFIBFloatField.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FRoundByScale := True;
end;

function TFIBFloatField.GetScale: Integer;
begin
  if FieldKind <> fkData then
    Result := -15
  else if DataSet is TFIBCustomDataSet then
    Result := TFIBCustomDataSet(DataSet).GetFieldScale(Self)
  else
    // no rounding, as TFloatField
    Result := 0;
end;

procedure TFIBFloatField.GetText(var Text: string; DisplayText: Boolean);
begin
  inherited GetText(Text, DisplayText);
  Text := Trim(Text)
end;

const
  MAXSHORT = 32767;
{$EXTERNALSYM MAXSHORT}

procedure TFIBFloatField.SetAsFloat(Value: Double);
var
  fi: PFIBFieldDescr;
begin
  if (FieldKind = fkData) and (DataSet is TFIBCustomDataSet) then
    begin
      fi := TFIBCustomDataSet(DataSet).FFieldDescrList[FieldNo - 1];
      if Assigned(fi) then
        case fi^.fdDataType of
          SQL_SHORT:
            if (Value > MAXSHORT * E10[fi^.fdDataScale]) or (Value < -MAXSHORT * E10[fi^.fdDataScale]) then
              RangeError(Value, -MAXSHORT * E10[fi^.fdDataScale], MAXSHORT * E10[fi^.fdDataScale]);

          SQL_LONG:
            if (Value > MaxInt * E10[fi^.fdDataScale]) or (Value < -MaxInt * E10[fi^.fdDataScale]) then
              RangeError(Value, -MaxInt * E10[fi^.fdDataScale], MaxInt * E10[fi^.fdDataScale]);
        end;
    end;
  if FRoundByScale and (Scale <> 0) then
    inherited SetAsFloat(RoundExtend(Value, -Scale))
  else
    inherited SetAsFloat(Value)
end;

{ TFIBBooleanField }

constructor TFIBBooleanField.Create(AOwner: TComponent);
begin
  inherited;
  FStringTrue := TrueStr;
  FStringFalse := FalseStr;
end;

function TFIBBooleanField.GetAsInteger: LongInt;
begin
  if Value then
    Result := 1
  else
    Result := 0
end;

function TFIBBooleanField.GetDataSize: Integer;
var
  D: TFIBCustomDataSet;
  fi: PFIBFieldDescr;
begin
  if (FieldKind <> fkData) or not (DataSet is TFIBCustomDataSet) then
    begin
      Result := inherited GetDataSize; // SizeOf( WordBool )
      Exit;
    end;
  D := TFIBCustomDataSet(DataSet);
  if D.FFieldDescrList.Capacity = 0 then
    begin
      Result := inherited GetDataSize; // SizeOf( WordBool )
      Exit;
    end;
  fi := D.FFieldDescrList[FieldNo - 1];
  Result := fi.fdDataSize;
end;

function TFIBBooleanField.StoreStrFalse: Boolean;
begin
  Result := FStringFalse <> 'False';
end;

function TFIBBooleanField.StoreStrTrue: Boolean;
begin
  Result := FStringTrue <> 'True';
end;

function TFIBBooleanField.GetAsString: string;
var
  B: LongBool;
begin
  B := false; // clear
  if ReadFieldData(Self, @B, SizeOf(B)) then
    if B then
      Result := FStringTrue
    else
      Result := FStringFalse
  else
    Result := '';
end;

procedure TFIBBooleanField.SetAsInteger(Value: LongInt); // override;
begin
  SetAsBoolean(Value <> 0)
end;

procedure TFIBBooleanField.SetAsString(const Value: string);
var
  StrValue: string;
begin
  if (Value = '1') or (Value = 'T') or (AnsiCompareText(Value, FStringTrue) = 0) then
    SetAsBoolean(True)
  else if (Value = '0') or (Value = 'F') or (AnsiCompareText(Value, FStringFalse) = 0) then
    SetAsBoolean(false)
  else
    begin
      StrValue := Value;
      inherited SetAsString(StrValue);
    end;
end;

procedure TFIBBooleanField.SetVarValue(const Value: Variant);
begin
  if VarType(Value) = vtString then
    SetAsString(Value)
  else
    inherited;
end;

function TFIBBooleanField.GetAsBoolean: Boolean;
var
  B: LongBool;
begin
  B := false; // clear
  if ReadFieldData(Self, @B, SizeOf(B)) then
    Result := B
  else
    Result := false;
end;

function TFIBBooleanField.GetAsVariant: Variant;
var
  B: LongBool;
begin
  B := false; // clear
  if ReadFieldData(Self, @B, SizeOf(B)) then
    Result := B
  else
    Result := Null;
end;

procedure TFIBBooleanField.SetAsBoolean(Value: Boolean);
var
  B: LongBool;
begin
  if Value then
    Long(B) := 1
  else
    Long(B) := 0;
  WriteFieldData(Self, @B, SizeOf(B));
end;

// Array support

{$IFDEF SUPPORT_ARRAY_FIELD}
constructor TFIBArrayField.Create(AOwner: TComponent); // override;
begin
  inherited Create(AOwner);
  FStreamIndex := -1;
end;

procedure TFIBArrayField.GetText(var Text: string; DisplayText: Boolean);
begin
  if IsNull then
    Text := '(Array)'
  else
    Text := '(ARRAY)'
end;

function TFIBArrayField.GetFIBXSQLVAR: TFIBXSQLVAR;
begin
  if not (DataSet is TFIBCustomDataSet) then
    Result := nil
  else
    with TFIBDataSet(DataSet).QSelect, TFIBDataSet(DataSet) do
      begin
        if not Prepared then
          Prepare;
        Result := QSelect[Self.FieldName]
      end;
end;

function TFIBArrayField.GetDimCount: Integer;
begin
  if GetFIBXSQLVAR = nil then
    Result := 0
  else
    Result := GetFIBXSQLVAR.DimensionCount
end;

function TFIBArrayField.GetElementType: TFieldType;
begin
  if GetFIBXSQLVAR = nil then
    Result := ftUnknown
  else
    Result := GetFIBXSQLVAR.ElementType
end;

function TFIBArrayField.GetDimension(Index: Integer): TISC_ARRAY_BOUND;
begin
  if GetFIBXSQLVAR = nil then
    FIBError(feInvalidColumnIndex, [nil])
  else
    Result := GetFIBXSQLVAR.Dimension[Index]
end;

function TFIBArrayField.GetArraySize: Integer;
begin
  if GetFIBXSQLVAR = nil then
    Result := 0
  else
    Result := GetFIBXSQLVAR.ArraySize
end;

function TFIBArrayField.GetArrayId: TISC_QUAD;
var
  ValueBuffer: PAnsiChar;
begin
  CheckFIBDataSet(Self, 'ArrayID');
  GetMem(ValueBuffer, SizeOf(TISC_QUAD));
  try
    ReadFieldData(Self, ValueBuffer, SizeOf(TISC_QUAD));
    Result := PISC_QUAD(ValueBuffer)^;
  finally
    FreeMem(ValueBuffer)
  end;
end;

// another dataset stores the bytes, as TBytesField
function TFIBArrayField.GetAsVariant: Variant;
begin
  if DataSet is TFIBCustomDataSet then
    Result := TFIBDataSet(DataSet).ArrayFieldValue(Self)
  else if DataSet = nil then
    Result := 0
  else
    Result := inherited GetAsVariant;
end;

procedure TFIBArrayField.SetAsVariant(const Value: Variant); // override;
begin
  if DataSet is TFIBCustomDataSet then
    TFIBDataSet(DataSet).SetArrayValue(Self, Value)
  else if DataSet <> nil then
    inherited SetAsVariant(Value);
end;

{$ENDIF}
{ TFIBBCDField }

constructor TFIBBCDField.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  SetDataType(ftBCD);
  Size := 8;
end;

procedure TFIBBCDField.AddExtended(const Value: Extended);
var
  oBCD: TBcd;
begin
  oBCD := ExtendedToBCD(Value, Size);
  BcdAdd(AsBcd, oBCD, oBCD);
  AsBcd := oBCD
end;

procedure TFIBBCDField.SubtractExtended(const Value: Extended);
var
  oBCD: TBcd;
begin
  oBCD := ExtendedToBCD(Value, Size);
  BcdSubtract(AsBcd, oBCD, oBCD);
  AsBcd := oBCD
end;

procedure TFIBBCDField.MultiplyExtended(const Value: Extended);
var
  oBCD: TBcd;
begin
  oBCD := ExtendedToBCD(Value, Size);
  BcdMultiply(AsBcd, oBCD, oBCD);
  AsBcd := oBCD
end;

procedure TFIBBCDField.DivideExtended(const Value: Extended);
var
  oBCD: TBcd;
begin
  oBCD := ExtendedToBCD(Value, Size);
  BcdDivide(AsBcd, oBCD, oBCD);
  AsBcd := oBCD
end;

procedure TFIBBCDField.AddBCD(const Value: TBcd);
var
  oBCD: TBcd;
begin
  BcdAdd(AsBcd, Value, oBCD);
  AsBcd := oBCD
end;

procedure TFIBBCDField.SubtractBCD(const Value: TBcd);
var
  oBCD: TBcd;
begin
  BcdSubtract(AsBcd, Value, oBCD);
  AsBcd := oBCD
end;

procedure TFIBBCDField.MultiplyBCD(const Value: TBcd);
var
  oBCD: TBcd;
begin
  BcdMultiply(AsBcd, Value, oBCD);
  AsBcd := oBCD
end;

procedure TFIBBCDField.DivideBCD(const Value: TBcd);
var
  oBCD: TBcd;
begin
  BcdDivide(AsBcd, Value, oBCD);
  AsBcd := oBCD
end;

procedure TFIBBCDField.LoadRoundByScale(Reader: TReader);
begin
  Reader.ReadBoolean
end;

procedure TFIBBCDField.DefineProperties(Filer: TFiler);
begin
  inherited;
  Filer.DefineProperty('RoundByScale', LoadRoundByScale, nil, false);
end;

class procedure TFIBBCDField.CheckTypeSize(Value: Integer);
begin
  { No need to check as the base type is currency, not BCD }
end;

procedure TFIBBCDField.SetDataSet(ADataSet: TDataSet);
begin
  FDataSet := ADataSet;
  inherited SetDataSet(ADataSet);
end;

function TFIBBCDField.GetAsCurrency: Currency;
begin
  if not HasScaledData then
    Result := inherited GetAsCurrency
  else if not GetValue(Result) then
    Result := 0;
end;

function TFIBBCDField.GetAsString: string;
var
  C: Int64;
  Success: Boolean;
begin
  if not HasScaledData then
    Result := inherited GetAsString
  else
    begin
      Success := GetData(@C);
      if Success then
        if Size = 0 then
          Result := IntToStr(C)
        else
          Result := BcdToStr(GetAsBCD)
      else
        Result := '';
    end;
end;

function TFIBBCDField.GetAsVariant: Variant;
var
  C: Int64;
  CurrencyValue: System.Currency;
begin
  if not HasScaledData then
    Result := inherited GetAsVariant
  else if not GetData(@C) then
    Result := Null
  else
    begin
      if Size = 0 then
        Result := C
      else if (Size <= 4) and RescaleInt64(C, Size, 4, PInt64(@CurrencyValue)^) then
        Result := CurrencyValue
      else
        begin
          VarFMTBcdCreate(Result, AsBcd);
    {$IFDEF C22}
    {$IFNDEF C23}
          Result := Result + 0; // Avoid bug BCD in XE
    {$ENDIF}
    {$ENDIF}
        end;
    end;
end;

function TFIBBCDField.GetDataSize: Integer;
begin
  // also a lookup field: its value is assigned through SetVarValue
  if HasScaledData then
    Result := SizeOf(Int64)
  else
    Result := inherited GetDataSize;
end;

// A FIBPlus dataset stores an Int64 scaled by Size; a calculated field and another dataset store
// the TBcd of TBCDField
function TFIBBCDField.HasScaledData: Boolean;
begin
  Result := (FieldKind <> fkCalculated) and (DataSet is TFIBCustomDataSet);
end;

function TFIBBCDField.ServerType: Integer;
var
  fi: PFIBFieldDescr;
begin

  if (FieldKind <> fkData) or not (DataSet is TFIBCustomDataSet) then
    Result := -1
  else
    begin
      fi := TFIBCustomDataSet(DataSet).FFieldDescrList[FieldNo - 1];
      Result := fi.fdDataType;
    end;
end;

procedure TFIBBCDField.GetText(var Text: string; DisplayText: Boolean);
var
  FmtStr: string;
  Digits: Integer;
  TC: Int64;
  Format: TFloatFormat;
begin
  if not HasScaledData then
    inherited GetText(Text, DisplayText)
  else
    begin
      if not GetData(@TC) then
        Text := ''
      else
        begin
          if DisplayText or (EditFormat = '') then
            FmtStr := DisplayFormat
          else
            FmtStr := EditFormat;
          if Size = 0 then
            begin
              if FmtStr = '' then
                begin
                  Text := IntToStr(TC)
                end
              else
                Text := FormatNumericString(FmtStr, IntToStr(TC));
            end
          else
    {$IFDEF C24}with FormatSettings do {$ENDIF}
              begin
                if FmtStr = '' then
                  begin
                    if Currency then
                      begin
                        Digits := CurrencyDecimals;
                        if DisplayText then
                          Format := ffCurrency
                        else
                          Format := ffFixed;
                        Text := ScaledCurrToStrF(TC, Size, Format, Digits);
                      end
                    else
                      begin
                        Digits := Size;
                        Text := Int64WithScaleToStr(TC, Digits, DecimalSeparator)
                      end;
                  end
                else if Size = 4 then
                  Text := FormatCurr(FmtStr, PCurrency(@TC)^)
                else
                  begin
                    Text := FormatNumericString(FmtStr, Int64WithScaleToStr(TC, Size, DecimalSeparator));
                  end;
              end;
        end;
    end;
end;

function TFIBBCDField.GetValue(var Value: Currency): Boolean;
var
  C: Int64;
begin
  if not HasScaledData then
    Result := inherited GetValue(Value)
  else if Size = 4 then
    Result := GetData(@Value)
  else
    begin
      C := 0;
      Result := GetData(@C);
      // the Currency bits, exact
      if Result and not RescaleInt64(C, Size, 4, PInt64(@Value)^) then
        raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
    end;
end;

procedure TFIBBCDField.SetAsString(const Value: string); // override;
begin
  if not HasScaledData then
    inherited SetAsString(Value)
  else
    begin
      if Value = '' then
        Clear
      else if (ServerType = SQL_INT64) then
        begin
          if (Size = 0) then
            SetAsInt64(StrToInt64(Value))
          else
            SetAsBCD(StrToBCD(Trim(Value)));
        end
      else
        inherited SetAsString(Value)
    end;
end;

procedure TFIBBCDField.SetAsCurrency(Value: Currency);
var
  C: Int64;
  Rounded: System.Currency;
begin
  if not HasScaledData then
    begin
      inherited SetAsCurrency(Value);
      Exit;
    end;
  // exact, rounded half away from zero as AsBCD and AsString
  if not RescaleInt64(PInt64(@Value)^, 4, Size, C) then
    raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
  try
    if (MinValue <> 0) or (MaxValue <> 0) then
      begin
        Rounded := Value;
        if Size < 4 then
          RescaleInt64(C, Size, 4, PInt64(@Rounded)^);
        if (Rounded < MinValue) or (Rounded > MaxValue) then
          RangeError(Rounded, MinValue, MaxValue);
      end;
    WriteFieldData(Self, @C, SizeOf(C));
  except
    on E: Exception do
      if Assigned(OnValidate) then
        raise
      else if Self.Name = '' then
        raise Exception.Create(CmpFullName(Self) + '.' + FieldName + sLineBreak + E.Message)
      else
        raise Exception.Create(CmpFullName(Self) + sLineBreak + E.Message);
  end;
end;

function TFIBBCDField.GetAsExtended: Extended;
var
  C: Int64;
  Success: Boolean;
begin
  if not HasScaledData then
    Exit(inherited GetAsExtended);
  Success := GetData(@C);
  if not Success then
    Result := 0
  else
    // the nearest Double: 10^-Size is not exact
    Result := C / IE10[Size];
end;

function TFIBBCDField.GetAsFloat: Double;
begin
  // TBCDField.GetAsExtended of a calculated field calls GetAsFloat
  if not HasScaledData then
    Result := inherited GetAsFloat
  else
    Result := GetAsExtended;
end;

{$IFDEF C21}
function TFIBBCDField.GetAsLargeInt: Largeint;
begin
  Result := GetAsInt64;
end;
{$ENDIF}

function TFIBBCDField.GetAsBCD: TBcd;
var
  C: Int64;
begin
  if not HasScaledData then
    Result := inherited GetAsBCD
  else
    begin
      if not GetData(@C) then
        C := 0;
      Int64ToBCD(C, Size, Result)
    end;
end;

procedure TFIBBCDField.SetAsBCD(const Value: TBcd);
var
  C: Int64;
  Scale: Byte;
begin
  if not HasScaledData then
    inherited SetAsBCD(Value)
  else
    begin
      if not BCDToInt64WithScale(Value, C, Scale) or not RescaleInt64(C, Scale, Size, C) then
        raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
      WriteFieldData(Self, @C, SizeOf(C));
    end;
end;

procedure TFIBBCDField.SetVarValue(const Value: Variant);
begin
  if VarIsNull(Value) then
    Clear
  else
    try
      if not HasScaledData then
        inherited SetVarValue(Value)
      else
        case VarType(Value) of
          varCurrency:
            SetAsCurrency(Value);
          varShortInt, varByte, varSmallint, varWord, varInteger, varLongWord, varInt64, varUInt64:
            SetAsInt64(Value);
        else
          if VarIsStr(Value) then
            SetAsString(Value)
          else if VarIsFMTBcd(Value) then
            SetAsBCD(VarToBcd(Value))
          else
            SetAsExtended(Value);
        end;
    except
      on EVariantError do
        DatabaseErrorFmt(SFieldValueError, [DisplayName]);
    end
end;

function TFIBBCDField.FieldModified: Boolean;
var
  OldIsNull: Boolean;
  CurIsNull: Boolean;
begin
  Result := (GetInternalData(CurIsNull) <> GetInternalOldData(OldIsNull)) or (CurIsNull xor OldIsNull);
end;

function TFIBBCDField.GetInternalData(var ValueIsNull: Boolean): Int64;
var
  Value: System.Currency;
begin
  // a calculated field gives the Currency bits: FieldModified compares it only by null
  if not HasScaledData then
    begin
      ValueIsNull := not GetValue(Value);
      if ValueIsNull then
        Result := 0
      else
        Result := PInt64(@Value)^;
      Exit;
    end;
  ValueIsNull := not GetData(@Result);
  if ValueIsNull then
    Result := 0;
end;

function TFIBBCDField.GetInternalOldData(var OldIsNull: Boolean): Int64;
var
  SaveState: TDataSetState;
begin
  if FieldKind in [fkData, fkInternalCalc] then
    begin
      SaveState := DataSet.State;
      TUnprotectedDataSet(DataSet).SetTempState(dsOldValue);
      try
        Result := GetInternalData(OldIsNull);
      finally
        TUnprotectedDataSet(DataSet).RestoreState(SaveState);
      end;
    end
  else
    begin
      OldIsNull := True;
      Result := 0;
    end;
end;

// Rounded half to even, as TBCDField.AsLargeInt
function TFIBBCDField.GetAsInt64: Int64;
var
  CurrencyValue: System.Currency;
begin
  if not HasScaledData then
    begin
      CurrencyValue := inherited GetAsCurrency;
      RescaleInt64(PInt64(@CurrencyValue)^, 4, 0, Result, True);
    end
  else if not GetData(@Result) then
    Result := 0
  else
    RescaleInt64(Result, Size, 0, Result, True);
end;

procedure TFIBBCDField.SetAsInt64(const Value: Int64);
var
  C: Int64;
begin
  if not HasScaledData then
    inherited SetVarValue(Value)
  else
  begin
    if not RescaleInt64(Value, 0, Size, C) then
      raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
    WriteFieldData(Self, @C, SizeOf(C));
  end;
end;

{$IFDEF C21}
procedure TFIBBCDField.SetAsLargeInt(Value: Largeint);
begin
  SetAsInt64(Value);
end;
{$ENDIF}

procedure TFIBBCDField.SetAsExtended(Value: Extended);
var
  C: Int64;
begin
  if not HasScaledData then
    inherited SetAsExtended(Value)
  // a Double is rounded as AsFloat
  else if Extended(Double(Value)) = Value then
    SetAsFloat(Value)
  else if ExtendedToScaledInt64(Value, Size, C) then
    WriteFieldData(Self, @C, SizeOf(C))
  else
    raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
end;

procedure TFIBBCDField.SetAsFloat(Value: Double);
var
  C: Int64;
begin
  // TField.SetAsExtended of another dataset calls SetAsFloat
  if not HasScaledData then
    inherited SetAsFloat(Value)
  else if DoubleToScaledInt64(Value, Size, C) then
    WriteFieldData(Self, @C, SizeOf(C))
  else
    raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
end;

// The value as an Int64 scaled by Size
function TFIBBCDField.GetData(Buffer: Pointer): Boolean;
var
  CurrencyValue: System.Currency;
begin
  if HasScaledData then
    try
      FDataAsComp := True;
      Result := ReadFieldData(Self, Buffer, SizeOf(Int64));
    finally
      FDataAsComp := False;
    end
  else
    begin
      Result := inherited GetValue(CurrencyValue);
      if Result and not RescaleInt64(PInt64(@CurrencyValue)^, 4, Size, PInt64(Buffer)^) then
        raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
    end;
end;

procedure TFIBBCDField.Assign(Source: TPersistent);
begin
  if FieldKind = fkCalculated then
    inherited Assign(Source)
  else if Source is TBCDField then
    begin
      AsString := BCDFieldAsString(TBCDField(Source), false)
    end
  else
    inherited Assign(Source);
end;

(*
  * TFIBDataLink - implementation
*)
constructor TFIBDataLink.Create(ADataSet: TFIBCustomDataSet);
begin
  inherited Create;
  FDataSet := ADataSet;
end;

destructor TFIBDataLink.Destroy;
begin
  FDataSet.FSourceLink := nil;
  inherited;
end;

procedure TFIBDataLink.DataSetChanged;
begin
  inherited DataSetChanged;
end;

function TFIBDataLink.GetDetailDataSet: TDataSet;
begin
  Result := FDataSet;
end;

procedure TFIBDataLink.ActiveChanged;
begin
  if Active then
    begin
      FDataSet.SourceChanged;
    end
  else if not Active then
    begin
      FDataSet.SourceDisabled;
    end;
end;

// Master posted from the detail Post (e.g. BeforePost)
function TFIBDataLink.DetailPosting: Boolean;
begin
  Result := (drsInPost in FDataSet.FRunState) and (FDataSet.State in dsEditModes);
end;

procedure TFIBDataLink.CheckBrowseMode;
begin
  if FDataSet.Active and not DetailPosting then
    FDataSet.CheckBrowseMode;
end;

// The posted record belongs to the new master key, a reopen would drop cached updates
procedure TFIBDataLink.ApplyMasterChangedInPost;
begin
  if FMasterChangedInPost then
    begin
      FMasterChangedInPost := false;
      FDataSet.SetParamsFromMaster;
    end;
end;

procedure TFIBDataLink.RecordChanged(Field: TField);
begin
  if (Field = nil) and (FDataSet.Active) then
    begin
      if DetailPosting then
        begin
          FMasterChangedInPost := True;
          Exit;
        end;
      if (not FDataSet.MasterFieldsChanged) then
        Exit;
      FDataSet.SourceChanged;
    end;
end;

(*
  * TFIBCustomDataSet - implementation
*)

function TFIBCustomDataSet.CreateInternalQuery(const QName: string): TFIBQuery;
begin
  Result := TFIBQuery.Create(Self);
{$IFDEF CSMonitor}
  Result.CSMonitorSupport.Enabled := FCSMonitorSupport.Enabled;
  Result.CSMonitorSupport.IncludeDatasetDescription := FCSMonitorSupport.IncludeDatasetDescription;
{$ENDIF}
  with Result do
    begin

      OnSQLChanging := SQLChanging;
      GoToFirstRecordOnExecute := false;
      ParamCheck := True;
      Options := [];
      Name := QName;
      StatementTimeout := FStatementTimeout;
    end;
end;

procedure TFIBCustomDataSet.SetStatementTimeout(Value: Cardinal);
var
  i: Integer;
begin
  if FStatementTimeout = Value then
    Exit;
  // checked here, so the loop never stops halfway; a query checks only while prepared
  if Assigned(Database) and Database.Connected and not (csLoading in ComponentState) then
    Database.RequireStatementTimeout(CmpPropPath(Self, 'StatementTimeout'), Value);
  for i := 0 to ComponentCount - 1 do
    if Components[i] is TFIBQuery then
      TFIBQuery(Components[i]).StatementTimeout := Value;
  FStatementTimeout := Value;
end;

constructor TFIBCustomDataSet.Create(AOwner: TComponent);
begin
  inherited;
  FBase := TFIBBase.Create(Self);
  FCurrentRecord := -1;
{$IFDEF CSMonitor}
  FCSMonitorSupport := TFIBCSMonitorSupport.Create(Self);
{$ENDIF}
  FFieldStreamList := TList.Create;
  FOpenedFieldStreams := TList.Create;
  FSourceLink := TFIBDataLink.Create(Self);
  FQDelete := CreateInternalQuery('DeleteQuery');
  FQInsert := CreateInternalQuery('InsertQuery');
  FQRefresh := CreateInternalQuery('RefreshQuery');
  FQUpdate := CreateInternalQuery('UpdateQuery');
  FQSelect := CreateInternalQuery('SelectQuery');
  FQCurrentSelect := FQSelect;
  FUpdateRecordTypes := [cusUnmodified, cusModified, cusInserted];
  BookmarkSize := SizeOf(TFIBBookmark);
  FFieldOriginRule := forTableAndFieldName;
  // Events...
  with FBase do
    begin
      OnDatabaseDisconnecting := DoDatabaseDisconnecting;
      OnDatabaseDisconnected := DoDatabaseDisconnected;
      OnDatabaseFree := DoDatabaseFree;
      OnTransactionEnding := DoTransactionEnding;
      OnTransactionEnded := DoTransactionEnded;
      OnTransactionFree := DoTransactionFree;
    end;

  if (csDesigning in ComponentState) and not(CmpInLoadedState(Self)) then
    begin
      FOptions := DefaultOptions;
      FDetailConditions := DefaultDetailConditions;
      FPrepareOptions := DefaultPrepareOptions;
    end
  else
    begin
      FOptions := StatDefDataSetOptions;
      FPrepareOptions := StatDefPrepareOptions;
    end;
  FSortFields := Null;
  FIgnoreLocateRecNo := -1;
  FRelationTables := TStringList.Create;
  with FRelationTables do
    begin
      Sorted := True;
      Duplicates := dupIgnore;
    end;

  if (csDesigning in ComponentState) and not CmpInLoadedState(Self) then
    Database := DefDataBase;
  FWaitEndMasterInterval := 300;
  FControlsEnabled := True;
  FFieldDescrList := TFIBFieldDescrList.Create;
{$IFNDEF NO_GUI}
  FSQLScreenCursor := crDefault;
{$ENDIF}
  FSQLs := TFIBSQLs.Create(Self);

  if AOwner is TFIBDatabase then
    Database := TFIBDatabase(AOwner)
  else if AOwner is TFIBTransaction then
    Transaction := TFIBTransaction(AOwner);
  FAutoUpdateOptions := TFIBAutoUpdateOptions.Create(Self);
  FFNFields := TStringList.Create;
  with FFNFields do
    begin
      Sorted := True;
      Duplicates := dupIgnore;
    end;
  FCacheModelOptions := TFIBCacheModelOptions.Create(Self);
  FAllowedUpdateKinds := [ukModify, ukInsert, ukDelete];

  FFilteredCacheInfo.NonVisibleRecords := TFIBSortedIntegerList.Create;
  FFilteredCacheInfo.AllRecords := -1;
  FBeforeCloseEvents := TFIBNotifyEventList.Create(Self);
  FAfterOpenEvents := TFIBNotifyEventList.Create(Self);
  FBeforeOpenEvents := TFIBNotifyEventList.Create(Self);
  FDefaultFormats := TFIBFormatFields.Create(Self);
  inherited OnPostError := DoOnPostError;
  inherited OnDeleteError := DoOnDeleteError;

  FUpdates := TList.Create;
  FDeletes := TList.Create;
  FInserts := TList.Create;

  FRecordCountQuery := TFIBQuery.Create(Self);
  FRecordCountQuery.ParamCheck := True;
  FLockQuery := TFIBQuery.Create(Self);
  FLockQuery.ParamCheck := True;

end;

destructor TFIBCustomDataSet.Destroy;
begin
  FreeAndNil(FMasterBlobs);
  FDefaultFormats.Free;
  FUpdates.Free;
  FDeletes.Free;
  FInserts.Free;

  if Assigned(FExecBlockStatement) then
    FExecBlockStatement.Free;
  if Assigned(FParams) then
    FParams.Free;
  FMidasOutParams.Free;
  if FGeneratorBeUsed then
    FreeHandleCachedQuery(Database, 'select gen_id(' + FAutoUpdateOptions.GeneratorName + ', ' +
      IntToStr(FAutoUpdateOptions.GeneratorStep) + ') from RDB$DATABASE');
  inherited Destroy;
{$IFDEF CSMonitor}
  FCSMonitorSupport.Free;
{$ENDIF}
  FSourceLink.Free;
  FBase.Free;
  ClearFieldStreamList;
  FFieldStreamList.Free;
  FOpenedFieldStreams.Free;
  FRelationTables.Free;
  FFieldDescrList.Free;
  FSQLs.Free;
  FreeAndNil(FFilterParser);
  FreeAndNil(FRecordsCache);
  FAutoUpdateOptions.Free;
  FreeAndNil(FFNFields);
  FKeyFieldsForBookMark.Free;
  FCacheModelOptions.Free;
  FreeMem(FPartition);
  FFilteredCacheInfo.NonVisibleRecords.Free;
end;

procedure TFIBCustomDataSet.Loaded;
begin
  if not(drsInClone in FRunState) then
    begin
      if csDesigning in ComponentState then
        Include(FRunState, drsInLoaded);
      try
        inherited
      finally
        Exclude(FRunState, drsInLoaded);
      end
    end;
end;

procedure TFIBCustomDataSet.CreateDetailTimer;
begin
  if not Assigned(FTimerForDetail) then
    begin
      FTimerForDetail := TFIBTimer.Create(Self);
      with FTimerForDetail do
        begin
          Interval := 0;
          Enabled := false;
          OnTimer := OpenByTimer;
        end;
    end;
end;

procedure TFIBCustomDataSet.CreateScrollTimer;
begin
  if not Assigned(FScrollTimer) then
    begin
      FScrollTimer := TFIBTimer.Create(Self);
      with FScrollTimer do
        begin
          Interval := 0;
          Enabled := false;
          OnTimer := DoOnEndScroll;
        end;
    end;
end;

function TFIBCustomDataSet.FN(const FieldName: string): TField; // FindField
var
  i: Integer;
  FName: string;
begin
  if FFNFields.Find(FieldName, i) then
    Result := TField(FFNFields.Objects[i])
  else
    begin
      if (Length(FieldName) > 0) and (FieldName[1] = '"') then
        FName := FastCopy(FieldName, 2, Length(FieldName) - 2)
      else
        FName := FieldName;
      Result := FindField(FName);
      if Assigned(Result) then
        FFNFields.AddObject(FieldName, Result)
    end;
end;

function TFIBCustomDataSet.FBN(const FieldName: string): TField; // FieldByName
begin
  Result := FN(FieldName);
  if Result = nil then
    DatabaseErrorFmt(SFieldNotFound, [FieldName], Self);
end;

function TFIBCustomDataSet.GetCacheSize: Integer;
begin
  Result := FRecordsCache.Size
end;

function TFIBCustomDataSet.GetConditions: TFIBConditions;
begin
  Result := QSelect.Conditions
end;

procedure TFIBCustomDataSet.SetConditions(Value: TFIBConditions);
begin
  QSelect.Conditions := Value
end;

procedure TFIBCustomDataSet.ApplyConditions(Reopen: Boolean = false);
begin
  Close;
  QSelect.Conditions.Apply;
  if Reopen then
    Open
end;

procedure TFIBCustomDataSet.CancelConditions;
begin
  Close;
  QSelect.Conditions.CancelApply;
end;

function TFIBCustomDataSet.GetOrderString: string;
begin
  Result := FQSelect.OrderClause
end;

procedure TFIBCustomDataSet.SetOrderString(const OrderTxt: string);
begin
  FQSelect.OrderClause := OrderTxt
end;

function TFIBCustomDataSet.GetFieldsString: string;
begin
  Result := FQSelect.FieldsClause
end;

procedure TFIBCustomDataSet.SetFieldsString(const Value: string);
begin
  FQSelect.FieldsClause := Value
end;

procedure TFIBCustomDataSet.Resync(Mode: TResyncMode);
begin
  if not Active then
    Exit;
  if drsInGotoBookMark in FRunState then
    try
      Exclude(FRunState, drsInGotoBookMark);
      if FLockResync > 0 then
        Dec(FLockResync)
      else
        inherited Resync([])
    finally
      EnableControls;
      EnableScrollEvents;
    end
  else if FLockResync = 0 then
    inherited Resync(Mode)
end;

function TFIBCustomDataSet.BookmarkValid(BookMark: TBookMark): Boolean;
begin
  // a closed dataset has no records cache
  if (BookMark = nil) or (FRecordsCache = nil) then
    Result := False
  else if (FCacheModelOptions.FCacheModelKind = cmkStandard) and (BookmarkSize = SizeOf(TFIBBookmark)) then
    Result := FRecordsCache.BookmarkValid(PFIBBookMark(BookMark)^.bRecordNumber)
  else
    Result := True;
end;

procedure TFIBCustomDataSet.Post;
begin
  // A Post called again from BeforePost (master/detail) would recurse
  if drsInPost in FRunState then
    Exit;
  Include(FRunState, drsInPost);
  try
    inherited Post;
  finally
    FLockResync := 0;
    Exclude(FRunState, drsInPost);
  end;
  FSourceLink.ApplyMasterChangedInPost;
end;

procedure TFIBCustomDataSet.PrepareAdditionalSelects;
const
  sign: array [Boolean] of Char = ('<', '>');
  sign1: array [Boolean] of Char = ('=', ' ');
var
  i: Integer;
  InvertedOrder: string;
  PartWhere: string;
  PartWhereDesc: string;
  sc: Integer;
  tf: TField;
  FN: string;
  LocateWhere: string;
  BaseSelectText: string;
  EqualCondition: string;
  ParName: string;
  NullableKey: Boolean;
  NullsFirstInOrder: Boolean;
  NullsAfter, NullsBefore: string;
  ParamIsNull, ParamIsNotNull: string;
  OrderNullsFirst, OrderNullsLast: Variant;
begin
  PartWhere := '';
  PartWhereDesc := '';

  sc := SortFieldsCount;
  if sc = 0 then
    FIBError(feOrderByNotParsed, [CmpFullName(Self)]);

  EqualCondition := '';

  BaseSelectText := ReadySelectText;
  // the two parses differ where the order has no NULLS clause
  OrderNullsFirst := GetOrderInfo(BaseSelectText, True);
  OrderNullsLast := GetOrderInfo(BaseSelectText, False);
  for i := sc downto 1 do
    with SortFieldInfo(i) do
      begin
        tf := FindField(FieldName);
        if Assigned(tf) then
          begin
            FN := FieldNameForSQL(TableAliasForField(FieldName), GetRelationFieldName(tf));
            ParName := '?' + FormatIdentifier(3, 'NEW_' + FieldName);

            NullableKey := Database.IsFB21OrMore and FFieldDescrList[tf.FieldNo - 1]^.fdNullable;
            if NullableKey then
              begin
                // without a NULLS clause Firebird sorts NULL as the lowest value
                NullsFirstInOrder := Asc;
                if not VarIsNull(OrderNullsFirst) and (VarArrayHighBound(OrderNullsFirst, 1) = sc - 1) and
                  (OrderNullsFirst[i - 1, 2] = OrderNullsLast[i - 1, 2]) then
                  NullsFirstInOrder := OrderNullsFirst[i - 1, 2];
                // NULLIF(FN, FN) gives the parameter the type of the field, "? is null" would not
                ParamIsNull := '(' + ParName + ' is not distinct from nullif(' + FN + ', ' + FN + '))';
                ParamIsNotNull := '(' + ParName + ' is distinct from nullif(' + FN + ', ' + FN + '))';
                if NullsFirstInOrder then
                  begin
                    NullsAfter := ' or (' + ParamIsNull + ' and (' + FN + ' is not null))';
                    NullsBefore := ' or ((' + FN + ' is null) and ' + ParamIsNotNull + ')';
                  end
                else
                  begin
                    NullsAfter := ' or ((' + FN + ' is null) and ' + ParamIsNotNull + ')';
                    NullsBefore := ' or (' + ParamIsNull + ' and (' + FN + ' is not null))';
                  end;
              end
            else
              begin
                NullsAfter := '';
                NullsBefore := '';
              end;
            if i < sc then
              begin
                // the query makes "=" with a NULL parameter an IS NULL test
                EqualCondition := ' and (' + FN + '=' + ParName + ')';
                PartWhere := '((' + PartWhere + EqualCondition + ') or (' + FN + sign[Asc] + ParName + ')' +
                  NullsAfter + ')';
                PartWhereDesc := '((' + PartWhereDesc + EqualCondition + ') or (' + FN + sign[not Asc] +
                  ParName + ')' + NullsBefore + ')';
              end
            else
              begin
                PartWhere := '((' + FN + sign[Asc] + ParName + ')' + NullsAfter + ')';
                PartWhereDesc := '((' + FN + sign[not Asc] + ParName + ')' + NullsBefore + ')';
              end;
          end;
      end;
  InvertedOrder := OrderStringTxt(BaseSelectText, i, i); // for macro changed order
  InvertedOrder := InvertOrderClause(InvertedOrder);
  BaseSelectText := FQSelect.SQL.Text;
  if not Assigned(FQSelectDesc) then
    FQSelectDesc := CreateInternalQuery('SelectDescQuery');
  with FQSelectDesc do
    begin
      Close;
      BeginModifySQLText;
      SQL.Text := BaseSelectText;
      OrderClause := InvertedOrder;
      Database := Self.Database;
      Transaction := Self.Transaction;
      PlanClause := FCacheModelOptions.FPlanForDescSQLs;
      EndModifySQLText;
    end;

  if not Assigned(FQSelectPart) then
    FQSelectPart := CreateInternalQuery('SelectPartQuery');
  with FQSelectPart do
    begin
      Close;
      Database := Self.Database;
      Transaction := Self.Transaction;
      SQL.Text := AddToWhereClause(BaseSelectText, PartWhere);
    end;

  if not Assigned(FQSelectDescPart) then
    FQSelectDescPart := CreateInternalQuery('SelectPartDescQuery');
  with FQSelectDescPart do
    begin
      Close;
      Database := Self.Database;
      Transaction := Self.Transaction;
      BeginModifySQLText;
      SQL.Text := AddToWhereClause(BaseSelectText, PartWhereDesc);
      PlanClause := FCacheModelOptions.FPlanForDescSQLs;
      OrderClause := InvertedOrder;
      EndModifySQLText;
    end;

  LocateWhere := '';
  for i := 0 to Pred(FKeyFieldsForBookMark.Count) do
    begin
      tf := FindField(FKeyFieldsForBookMark.Strings[i]);
      if Assigned(tf) then
        begin
          FN := FieldNameForSQL(TableAliasForField(tf.FieldName), GetRelationFieldName(tf));
          if i > 0 then
            LocateWhere := LocateWhere + ' and ';
          LocateWhere := LocateWhere + '(' + FN + '=?' + FormatIdentifier(3, LocateParamPrefix + tf.FieldName) + ')';
        end;
    end;

  if not Assigned(FQBookMark) then
    FQBookMark := CreateInternalQuery('SelectLocate');
  with FQBookMark do
    begin
      Close;
      Database := Self.Database;
      Transaction := Self.Transaction;
      SQL.Text := AddToWhereClause(BaseSelectText, LocateWhere);
    end;
end;

function TFIBCustomDataSet.CanHaveLimitedCache: Boolean;
var
  i: Integer;
  pc: Integer;
begin
  Result := not CachedUpdates and (OrderClause <> '') and (AutoCommit or (UpdateTransaction = Transaction));

  if Result then
    begin
      pc := Pred(ParamCount);
      for i := 0 to pc do
        if IsNewParamName(Params[i].Name) then
          begin
            Result := false;
            Exit;
          end;
    end;
end;

procedure TFIBCustomDataSet.SetCacheModelOptions(aCacheModelOptions: TFIBCacheModelOptions);
begin
  FCacheModelOptions.Assign(aCacheModelOptions);
end;

procedure TFIBCustomDataSet.SetAutoUpdateOptions(Value: TFIBAutoUpdateOptions);
begin
  FAutoUpdateOptions.Assign(Value);
end;

function TFIBCustomDataSet.GetBufferChunks: Integer;
begin
  Result := FCacheModelOptions.FBufferChunks
end;

procedure TFIBCustomDataSet.SetBufferChunks(Value: Integer);
begin
  FCacheModelOptions.BufferChunks := Value
end;

function TFIBCustomDataSet.StoreUpdTransaction: Boolean;
begin
  Result := (FQDelete.Transaction <> FQSelect.Transaction) or (csAncestor in ComponentState)
end;

procedure TFIBCustomDataSet.SetUpdateTransaction(Value: TFIBTransaction);
begin
  if FRefreshTransactionKind = tkUpdateTransaction then
    FQRefresh.Transaction := Value;
  if Assigned(FQDelete.Transaction) then
    with FQDelete.Transaction do
      begin
        RemoveEvent(DoBeforeStartUpdateTransaction, tetBeforeStartTransaction);
        RemoveEvent(DoAfterStartUpdateTransaction, tetAfterStartTransaction);
        RemoveEndEvent(DoBeforeEndUpdateTransaction, tetBeforeEndTransaction);
        RemoveEndEvent(DoAfterEndUpdateTransaction, tetAfterEndTransaction);
      end;
  FQDelete.Transaction := Value;
  FQInsert.Transaction := Value;
  FQUpdate.Transaction := Value;
  if Assigned(Value) then
    begin
      Value.AddEvent(DoBeforeStartUpdateTransaction, tetBeforeStartTransaction);
      Value.AddEvent(DoAfterStartUpdateTransaction, tetAfterStartTransaction);
      Value.AddEndEvent(DoBeforeEndUpdateTransaction, tetBeforeEndTransaction);
      Value.AddEndEvent(DoAfterEndUpdateTransaction, tetAfterEndTransaction);
    end;
end;

function TFIBCustomDataSet.GetUpdateTransaction: TFIBTransaction;
begin
  Result := FQUpdate.Transaction
end;

procedure TFIBCustomDataSet.ReopenLocate(const LocateFieldNames: string);
var
  NeedKeepCurrent: Boolean;
  LocateFields: string;
  NewValues: array of Variant;
  i, j, R: Integer;
  OldActiveRecord: Integer;
begin
  CheckNotUniDirectional;
  if FRecordCount > 0 then
    NeedKeepCurrent := (LocateFieldNames <> '') or (not EmptyStrings(QRefresh.SQL) and InternalRefreshRow(QRefresh,
      GetActiveBuf))
  else
    NeedKeepCurrent := false;
  R := GetRecNo;
  OldActiveRecord := ActiveRecord;
  if NeedKeepCurrent then
    begin
      LocateFields := LocateFieldNames;
      SetLength(NewValues, 0);
      j := 0;
      if LocateFields = '' then
        begin
          for i := 0 to Pred(FieldCount) do
            if (Fields[i].FieldKind = fkData) and not(Fields[i].IsBlob)
    {$IFDEF SUPPORT_ARRAY_FIELD}
              and not(Fields[i] is TFIBArrayField)
    {$ENDIF}
            then
              begin
                if j > 0 then
                  LocateFields := LocateFields + ';';
                LocateFields := LocateFields + Fields[i].FieldName;
                SetLength(NewValues, j + 1);
                NewValues[j] := Fields[i].Value;
                Inc(j);
              end;
          NeedKeepCurrent := LocateFields <> '';
        end
      else
        begin
          repeat
            i := PosCh(';', LocateFields);
            SetLength(NewValues, j + 1);
            if i = 0 then
              NewValues[j] := FBN(LocateFields).Value
            else
              begin
                NewValues[j] := FBN(FastCopy(LocateFields, 1, i - 1)).Value;
                LocateFields := FastCopy(LocateFields, i + 1, MaxInt);
              end;
            Inc(j);
          until i = 0;
          LocateFields := LocateFieldNames;
        end;
    end;
  DisableControls;
  DisableScrollEvents;
  try
    CloseOpen(false);
    if NeedKeepCurrent then
      begin
        if FRecordCount < R then
          FetchNext(R - FRecordCount);
        if InternalLocate(LocateFields, NewValues, [], True) then
          begin
            SetRecordPosInBuffer(OldActiveRecord);
          end;
      end;
  finally
    EnableControls;
    EnableScrollEvents;
  end;
end;

procedure TFIBCustomDataSet.FullRefresh;
begin
  InternalFullRefresh
end;

procedure TFIBCustomDataSet.InternalFullRefresh(NeedResync: Boolean = True; ReopenRefreshSQL: Boolean = True);
var
  R, R1: Integer;
begin
  case FCacheModelOptions.CacheModelKind of
    cmkStandard: ReopenLocate('');
    cmkLimitedBufferSize:
      if Active then
        begin
          DoBeforeRefresh;
          R := GetRealRecNo;
          R1 := R mod FCacheModelOptions.FBufferChunks;
          if R1 = 0 then
            R1 := FCacheModelOptions.FBufferChunks;
          FRecordsCache.SaveOldBuffer(R1);
          AssignSQLObjectParams(QRefresh, [Self]);
          RefreshAround(QRefresh, R, false, ReopenRefreshSQL);
          ClearFieldStreamList;
          if NeedResync then
            Resync([]);
          DoAfterRefresh;
        end
      else
        Open;
  end;
end;

function TFIBCustomDataSet.FetchNext(FetchCount: Integer): Integer;
var
  iCurScreenState: Integer;
begin
  Result := 0;
  if AllFetched then
    Exit;
  ChangeScreenCursor(iCurScreenState);
  try
    while (Result < FetchCount) and (FQSelect.Next <> nil) do
      begin
        FetchRecordToCache(FQSelect, FRecordCount);
        Inc(FRecordCount);
        Inc(Result)
      end;
  finally
    RestoreScreenCursor(iCurScreenState);
  end
end;
/// / PrepareOptions Stream

{$DEFINE FIB_IMPLEMENT}
{$I FIBDataSetPT.inc}
{$UNDEF FIB_IMPLEMENT}

function TFIBCustomDataSet.GetXSQLVAR(Fld: TField): TXSQLVAR;
begin
  if (Fld = nil) or (Fld.FieldKind <> fkData) then
    begin
      FillChar(Result, SizeOf(Result), 0);
      Result.SQLType := -1;
      Exit;
    end;
  if FieldDefs.Count = 0 then
    FieldDefs.Update;
  if Assigned(QSelect.Database) and Assigned(QSelect.Transaction) and (QSelect.SQL.Count > 0) then
    begin
      if not QSelect.Prepared then
        QSelect.Prepare;
      if QSelect.Current.Count > 0 then
        begin
          if not Active and (Fld.FieldNo = 0) then
            BindFields(True);
          Result := QSelect.Current[Fld.FieldNo - 1].Data^
        end
      else
        Result.SQLType := -1;
    end
  else
    Result.SQLType := -1;
end;

function TFIBCustomDataSet.GetFieldScale(Fld: TNumericField): Short;
begin
  Result := 100;
  if (Fld = nil) or (Fld.FieldKind <> fkData) then
    Exit;
  with GetXSQLVAR(Fld) do
    if SQLType <> -1 then
      Result := sqlscale
end;

function TFIBCustomDataSet.GetRelationTableName(Field: TObject): string;
var
  fi: PFIBFieldDescr;
begin
  Result := '';
  if (Field = nil) then
    Exit;
  if Field is TField then
    begin
      case TField(Field).FieldKind of
        fkData:
          begin
            if QSelect.Prepared then
              with GetXSQLVAR(TField(Field)) do
                begin
                  if SQLType <> -1 then
                    Result := QSelect.Current[TField(Field).FieldNo - 1].RelationName
                end
            else
              begin
                fi := FFieldDescrList[TField(Field).FieldNo - 1];
                Result := fi^.fdRelationTable
              end
          end;
        fkCalculated: Result := 'CALCULATED';
        fkLookup:
          if TField(Field).LookupDataSet is TFIBCustomDataSet then
            with TFIBCustomDataSet(TField(Field).LookupDataSet) do
              Result := GetRelationTableName
                (FindField(TField(Field).LookupResultField))
      end;
    end
  else if Field is TFieldDef then
    begin
      if QSelect.Prepared then
        with QSelect.Current[TFieldDef(Field).FieldNo - 1] do
          begin
            if Data^.SQLType <> -1 then
              Result := RelationName;
          end
      else
        begin
          fi := FFieldDescrList[TFieldDef(Field).FieldNo - 1];
          Result := fi^.fdRelationTable
        end
    end;
end;

function TFIBCustomDataSet.GetRelationFieldName(Field: TObject): string;
var
  fi: PFIBFieldDescr;
begin
  Result := '';
  if (Field = nil) then
    Exit;
  if Field is TField then
    begin
      case TField(Field).FieldKind of
        fkData:
          begin
            if QSelect.Prepared then
              with GetXSQLVAR(TField(Field)) do
                begin
                  if SQLType <> -1 then
                    Result := QSelect.Current[TField(Field).FieldNo - 1].SqlName;
                end
            else
              begin
                fi := FFieldDescrList[TField(Field).FieldNo - 1];
                Result := fi^.fdRelationField
              end
          end;
        fkCalculated: Result := TField(Field).FieldName;
        fkLookup:
          if TField(Field).LookupDataSet is TFIBCustomDataSet then
            with TFIBCustomDataSet(TField(Field).LookupDataSet) do
              Result := GetRelationFieldName
                (FindField(TField(Field).LookupResultField))
      end;
    end
  else if Field is TFieldDef then
    begin
      if QSelect.Prepared then
        with QSelect.Current[TFieldDef(Field).FieldNo - 1] do
          begin
            if Data^.SQLType <> -1 then
              Result := SqlName;
          end
      else
        begin
          fi := FFieldDescrList[TFieldDef(Field).FieldNo - 1];
          Result := fi^.fdRelationField
        end
    end;
  if Result = 'DB_KEY' then
    Result := 'RDB$DB_KEY'
end;

function TFIBCustomDataSet.AdjustCurrentRecord(Buffer: Pointer; GetMode: TGetMode): TGetResult;
begin
  (*
    * Skip over all invisible records.
  *)
  if FCacheModelOptions.CacheModelKind = cmkLimitedBufferSize then
    begin
      Result := grOk;
      Exit;
    end;

  if Assigned(Buffer) then
    while not IsVisible(Buffer) do
      begin
        if GetMode = gmPrior then
          begin
            if FCurrentRecord >= 0 then
              Dec(FCurrentRecord);
            if FCurrentRecord = -1 then
              begin
                Result := grBOF;
                Exit;
              end;
            ReadRecordCache(FCurrentRecord, Buffer, false);
          end
        else
          begin
            Inc(FCurrentRecord);
            if (FCurrentRecord = FRecordCount) then
              begin
                if (not FQSelect.Eof) and (FQSelect.Next <> nil) then
                  begin
                    FetchCurrentRecordToBuffer(FQSelect, FCurrentRecord, Buffer);
                    Inc(FRecordCount);
                  end
                else
                  begin
                    Result := grEOF;
                    Exit;
                  end;
              end
            else
              ReadRecordCache(FCurrentRecord, Buffer, false);
          end;
      end;
  Result := grOk;
end;

function TFIBCustomDataSet.GetAllFetched: Boolean;
begin
  Result := QSelect.Eof
end;

procedure TFIBCustomDataSet.BatchInput(InputObject: TFIBBatchInputStream; SQLKind: TFIBSQLKind);
begin
  case SQLKind of
    skInsert: FQInsert.BatchInput(InputObject);
    skModify: FQUpdate.BatchInput(InputObject);
    FIBDataSet.skDelete: FQDelete.BatchInput(InputObject);
    skRefresh: FQRefresh.BatchInput(InputObject);
    else
      FQInsert.BatchInput(InputObject);
  end;
end;

procedure TFIBCustomDataSet.BatchOutput(OutputObject: TFIBBatchOutputStream);
var
  Qry: TFIBQuery;
  i: Integer;
begin
  Qry := TFIBQuery.Create(Self);
{$IFDEF CSMonitor}
  Qry.CSMonitorSupport.Enabled := FCSMonitorSupport.Enabled;
  Qry.CSMonitorSupport.IncludeDatasetDescription := FCSMonitorSupport.IncludeDatasetDescription;
{$ENDIF}
  Qry.StatementTimeout := FStatementTimeout;
  with Qry do
    try
      Database := FBase.Database;
      Transaction := FBase.Transaction;
      SQL.Assign(FQSelect.SQL);
      Prepare;
      for i := 0 to Pred(Params.Count) do
        Params[i].Assign(Self.Params[i]);
      BatchOutput(OutputObject);
    finally
      Free;
    end;
end;

procedure TFIBCustomDataSet.CancelUpdates;
var
  i: Integer;
begin
  DisableControls;
  try
    if State in [dsEdit, dsInsert] then
      Cancel;
    if (FCountUpdatesPending = 0) or not FCachedUpdates then
      Exit;
    for i := 0 to Pred(FRecordCount) do
      InternalRevertRecord(i, false);
    FCountUpdatesPending := 0;
    RefreshFilters;
    if Assigned(FRecordsCache) then
      FRecordsCache.ClearLog;
  finally
    EnableControls;
  end;
end;

procedure TFIBCustomDataSet.CheckDatasetClosed(const Reason: string);
begin
  if FOpen then
    FIBError(feDataSetOpen, [Reason, CmpFullName(Self)]);
end;

procedure TFIBCustomDataSet.CheckDatasetOpen(const Reason: string);
begin
  if State = dsInactive then
    FIBError(feDataSetClosed, [Reason, CmpFullName(Self)]);
end;

procedure TFIBCustomDataSet.CheckNotUniDirectional;
begin
  if UniDirectional then
    FIBError(feDataSetUniDirectional, [CmpFullName(Self)]);
end;

function TFIBCustomDataSet.CanEdit: Boolean;
var
  Buff: PFIBRecordData;
begin
  Buff := PFIBRecordData(GetActiveBuf);
  Result := (((not EmptyStrings(FQUpdate.SQL)) or
    ((Buff <> nil) and (TFIBCachedUpdateStatus(Buff^.rdFlags and 7) = cusInserted) and FCachedUpdates) or
    ExistActiveUpdateObjects(ukModify) or WillGenerateSQLs or (CachedUpdates and Assigned(OnUpdateRecord))) and
    (ukModify in FAllowedUpdateKinds)) or (drsInCacheRefresh in FRunState);
end;

function TFIBCustomDataSet.CanInsert: Boolean;
begin
  Result := ((not EmptyStrings(FQInsert.SQL) or ExistActiveUpdateObjects(ukInsert) or WillGenerateSQLs or
    (CachedUpdates and Assigned(OnUpdateRecord))) and (ukInsert in FAllowedUpdateKinds)) or
    (drsInCacheRefresh in FRunState);
end;

function TFIBCustomDataSet.CanDelete: Boolean;
begin
  Result := (not EmptyStrings(FQDelete.SQL) or ExistActiveUpdateObjects(ukDelete) or WillGenerateSQLs or
    (CachedUpdates and Assigned(OnUpdateRecord))) and (ukDelete in FAllowedUpdateKinds);
end;

procedure TFIBCustomDataSet.CheckFieldCompatibility(Field: TField; FieldDef: TFieldDef);
begin
  with Field do
    case DataType of
      ftDate, ftTime, ftDateTime:
        if DataType <> FieldDef.DataType then
          DatabaseErrorFmt(SFieldTypeMismatch, [DisplayName, FieldTypeNames[DataType],
            FieldTypeNames[FieldDef.DataType]], Self);
      else
        inherited CheckFieldCompatibility(Field, FieldDef);
    end;
end;

procedure TFIBCustomDataSet.CheckInactive;
begin
  if not(drsDontCheckInactive in FRunState) then
    inherited CheckInactive;
end;

procedure TFIBCustomDataSet.CheckEditState;
var
  RState: TDataSetState;
begin
  CheckActive;
  if State in [dsNewValue, dsOldValue] then
    RState := FPriorState
  else
    RState := State;
  case RState of
    dsEdit:
      if not CanEdit then
        FIBError(feCannotUpdate, [CmpFullName(Self)]);
    dsInsert:
      if not CanInsert then
        FIBError(feCannotInsert, [CmpFullName(Self)]);
    else
      FIBError(feNotInEditState, [CmpFullName(Self)])
  end;
end;

procedure TFIBCustomDataSet.ClearFieldStreamList;
var
  i: TFIBListIndex;
begin
  if Assigned(FFieldStreamList) then
    for i := FFieldStreamList.Count - 1 downto 0 do
      TFIBFieldStream(FFieldStreamList[i]).Free;
end;

// The global container gets the events directly when the container of the dataset does not
// pass them on to it through its MasterContainer chain
function TFIBCustomDataSet.UseGlobalContainer: Boolean;
var
  Container: TDataSetsContainer;
begin
  Result := GlobalContainer <> nil;
  Container := FContainer;
  while Result and (Container <> nil) do
  begin
    Result := Container <> GlobalContainer;
    Container := Container.MasterContainer;
  end;
end;

function TFIBCustomDataSet.CompareFieldValues(Field: TField; const S1, S2: Variant): Integer;
var
  Compared: Boolean;
  ContainerResult: Integer;
begin
  Compared := False;
  // a container does not pass comparisons on to its MasterContainer
  if (GlobalContainer <> nil) and (FContainer <> GlobalContainer) then
    Compared := GlobalContainer.DataSetCompareFieldValues(Self, Field, S1, S2, Result);

  // the comparison of the dataset's own container wins
  if (FContainer <> nil) and FContainer.DataSetCompareFieldValues(Self, Field, S1, S2, ContainerResult) then
  begin
    Compared := True;
    Result := ContainerResult;
  end;

  if not Compared then
    // For Sort String fields
    if Assigned(FOnCompareFieldValues) then
      Result := FOnCompareFieldValues(Field, S1, S2)
    else
      Result := StdCompareValues(Field, S1, S2);
end;

function TFIBCustomDataSet.StdCompareValues(Field: TField; const S1, S2: Variant): Integer;
begin
  if VarIsNull(S1) then
    begin
      if VarIsNull(S2) then
        Result := 0
      else
        Result := -1;
    end
  else
    begin
      if VarIsNull(S2) then
        Result := 1
      else
        case Field.DataType of
          ftString:
  {$IFDEF UNICODE_TO_STRING_FIELDS}
            if (Field is TFIBStringField) and (TFIBStringField(Field).CodePage = FIBCodePageUTF8) then
              Result := WideCompareStr(S1, S2)
            else
              Result := AnsiCompareStr(S1, S2);
  {$ELSE}
            Result := AnsiCompareStr(S1, S2);
  {$ENDIF}
          ftWideString: Result := WideCompareStr(S1, S2);
          else
            Result := CompareVariants(S1, S2);
        end;
    end;
end;

function TFIBCustomDataSet.StdAnsiCompareString(Field: TField; const S1, S2: Variant): Integer;
begin
  if VarIsNull(S1) or VarIsNull(S2) then
    Result := StdCompareValues(Field, S1, S2)
  else if Field.DataType in [ftString, ftFixedChar] then
    Result := AnsiCompareStr(S1, S2)
  else
    Result := StdCompareValues(Field, S1, S2);
end;

function TFIBCustomDataSet.AnsiCompareString(Field: TField; const val1, val2: Variant): Integer;
var
  i, L1, L2: Integer;
  up1, up2: Boolean;
  S1, S2: string;
begin
  if VarIsNull(val1) or VarIsNull(val2) then
    Exit(StdCompareValues(Field, val1, val2));
  if Field.DataType in [ftString, ftFixedChar] then
    begin
      S1 := val1;
      S2 := val2;
      L1 := Length(S1);
      L2 := Length(S2);
      if L1 > L2 then
        begin
          L1 := L2;
          Result := 1
        end
      else if L1 < L2 then
        Result := -1
      else
        Result := 0;
      for i := 1 to L1 do
        if (S1[i] <> S2[i]) then
          begin
            up1 := S1[i] = AnsiUpperCase(S1[i]);
            up2 := S2[i] = AnsiUpperCase(S2[i]);
            if up1 then
              begin
                if up2 then
                  Result := AnsiCompareStr(S1[i], S2[i])
                else
                  Result := -1
              end
            else
              begin
                if up2 then
                  Result := 1
                else
                  Result := AnsiCompareStr(S1[i], S2[i])
              end;
            Exit;
          end;
    end
  else
    Result := StdCompareValues(Field, val1, val2);
end;

procedure TFIBCustomDataSet.DoDatabaseDisconnecting(Sender: TObject);
begin
  if Active then
    begin
      if ((poDontCloseAfterEndTransaction in Options) or FCachedUpdates) and
        not(csDestroying in ComponentState) and not(csDesigning in ComponentState) then
        FetchAll
      else
        Active := false;
    end;
  FPrepared := false;
  if Assigned(FDatabaseDisconnecting) then
    FDatabaseDisconnecting(Sender);
end;

procedure TFIBCustomDataSet.DoDatabaseDisconnected(Sender: TObject);
begin
  if Assigned(FDatabaseDisconnected) then
    FDatabaseDisconnected(Sender);
end;

procedure TFIBCustomDataSet.DoDatabaseFree(Sender: TObject);
begin
  if Assigned(FDatabaseFree) then
    FDatabaseFree(Sender);
end;

procedure TFIBCustomDataSet.DoTransactionEnding(Sender: TObject);
begin
  if Assigned(FTransactionEnding) then
    FTransactionEnding(Sender);
  if Transaction.State in [tsDoRollback, tsDoCommit] then
    if Active then
      begin
        if ((poDontCloseAfterEndTransaction in Options) or FCachedUpdates) and not(csDestroying in ComponentState) and
          not(csDesigning in ComponentState) then
          begin
            FetchAll;
            if QSelect.Open then
              QSelect.Close;
          end
        else
          Active := false;
      end;
end;

procedure TFIBCustomDataSet.DoTransactionEnded(Sender: TObject);
begin
  if Assigned(FTransactionEnded) then
    FTransactionEnded(Sender);
end;

procedure TFIBCustomDataSet.DoTransactionFree(Sender: TObject);
begin
  if Assigned(FTransactionFree) then
    FTransactionFree(Sender);
end;

// Read the record from FQSelect.Current into cache (temporary file)

const
  IBBuffDateDelta = 678576;
  FMSecsPerDay: Single = MSecsPerDay;

type
  TFriendFieldStream = class(TFIBFieldStream);
  PTimeStamp = ^TTimeStamp;

procedure TFIBCustomDataSet.FetchRecordToCache(Qry: TFIBQuery; RecordNumber: Integer);
var
  p: PFIBSavedRecordData;
  pbd: PFIBFieldStreamArray;
  i, j, C: Integer;
  LocalData: TFIBDataBuffer;
  StopFetching: Boolean;
  qda: TFIBXSQLDA;
  FieldLength: Integer;
  fi: PFIBFieldDescr;
  Buffer: TRecordBuffer;
  curVar: TFIBXSQLVAR;
begin
  StopFetching := false;
  if FUniDirectional or (FCacheModelOptions.CacheModelKind = cmkLimitedBufferSize) then
    RecordNumber := RecordNumber mod FCacheModelOptions.FBufferChunks;
  Buffer := FRecordsCache.PrepareMemory(RecordNumber + 1);
  p := PFIBSavedRecordData(Buffer);
  qda := Qry.Current;
  // Make sure blob cache is empty
  pbd := PFIBFieldStreamArray(Buffer + FStreamsCacheOffset);
  if not(drsInRefreshRow in FRunState) then
    for i := 0 to StreamFieldCount - 1 do
      begin
        if pbd^[i] <> nil then
          begin
            if (pbd^[i].IndexInList >= 0) and (pbd^[i].IndexInList < FFieldStreamList.Count) then
              if (pbd^[i] = FFieldStreamList[pbd^[i].IndexInList]) then
                pbd^[i].Free;
            pbd^[i] := nil
          end
      end;

  // Get record information
  p^.rdFlags := Byte(cusUnmodified);
  // Load up the fields
  C := qda.Count - 1;

  for i := 0 to C do
    begin
      curVar := qda[i];
      if (Qry = FQSelect) then
        j := i + 1
      else
        j := FQSelect.FieldIndex[curVar.Name] + 1;
      if j > 0 then
        with p^, p^.rdFields[j] do
          begin
            fi := FFieldDescrList.List.List[j - 1];
            with curVar.Data^ do
              fdIsNull := (fi^.fdNullable and (sqlind <> nil) and (sqlind^ = -1));

            if fdIsNull then
              begin
                case fi^.fdDataType of
                  SQL_VARYING, SQL_TEXT:
                    begin
                      if fi^.fdIsSeparateString then
                        begin
                          FRecordsCache.ClearStringValue(fi^.fdStrIndex, RecordNumber);
                        end;
                      Continue;
                    end;
                  SQL_BLOB, SQL_ARRAY: ;
                  else // case
                    Continue;
                end;
              end;

            LocalData := curVar.Data^.sqldata;
            case fi^.fdDataType of
              SQL_TIMESTAMP:
                with PISC_QUAD(LocalData)^ do
                  begin
                    PDouble(@Buffer[fi^.fdDataOfs - DiffSizesRecData])^ :=
                      (gds_quad_high + IBBuffDateDelta) * FMSecsPerDay + (gds_quad_low div 10);
                  end;
              SQL_TYPE_DATE:
                begin
                  PInteger(@Buffer[fi^.fdDataOfs - DiffSizesRecData])^ := PISC_DATE(LocalData)^ + IBBuffDateDelta;
                end;
              SQL_TYPE_TIME:
                begin
                  PInteger(@Buffer[fi^.fdDataOfs - DiffSizesRecData])^ := Integer(PISC_TIME(LocalData)^ div 10);
                end;
              SQL_INT64:
                if (fi^.fdDataScale < -4) and not(psSQLINT64ToBCD in PrepareOptions) then
                  begin
                    PDouble(@Buffer[fi^.fdDataOfs - DiffSizesRecData])^ := curVar.AsDouble;
                  end
                else
                  begin
                    PInt64(@Buffer[fi^.fdDataOfs - DiffSizesRecData])^ := PInt64(LocalData)^
                  end;
              SQL_VARYING:
                begin
                  FieldLength := PWord(LocalData)^;
                  // It is isc_vax_integer(LocalData, 2);
                  if FieldLength = 0 then
                    begin
                      if fi^.fdIsSeparateString then
                        FRecordsCache.ClearStringValue(fi^.fdStrIndex, RecordNumber)
                      else
                        FillChar(Buffer[fi^.fdDataOfs - DiffSizesRecData], fi^.fdDataSize, 0)
                    end
                  else
                    begin
                      Inc(PByte(LocalData), 2);
                      if FieldLength < fi^.fdDataSize then
                        PAnsiChar(LocalData)[FieldLength] := #0;

                      if fi^.fdIsSeparateString then
                        FRecordsCache.SetStringFromPChar(fi^.fdStrIndex, RecordNumber,
                          PAnsiChar(LocalData), FieldLength, false)
                      else
                        begin
                          // no bytes of the previous row after the value
                          if FieldLength < fi^.fdDataSize then
                            FillChar(PAnsiChar(LocalData)[FieldLength], fi^.fdDataSize - FieldLength, 0);
                          Move(LocalData^, Buffer[fi^.fdDataOfs - DiffSizesRecData], fi^.fdDataSize);
                        end;
                    end;
                end;
              SQL_TEXT:
                if fi^.fdIsSeparateString then
                  begin
                    FRecordsCache.SetStringFromPChar(fi^.fdStrIndex, RecordNumber, PAnsiChar(LocalData), -1, True);
                  end
                else
                  begin
                    if not fdIsNull then
                      Move(LocalData^, Buffer[fi^.fdDataOfs - DiffSizesRecData], fi^.fdDataSize)
                    else
                      FillChar(Buffer[fi^.fdDataOfs - DiffSizesRecData], fi^.fdDataSize, 0)
                  end;

              else
                // BLOBS and BOOLEAN BLOB_ID
                if fdIsNull then
                  FillChar(LocalData^, fi^.fdDataSize, 0) // for Blob only
                else
                  Move(LocalData^, Buffer[fi^.fdDataOfs - DiffSizesRecData], fi^.fdDataSize);
            end;
          end;
    end;
  if (drsInRefreshRow in FRunState) then
    begin
      for i := 0 to StreamFieldCount - 1 do
        if pbd^[i] <> nil then
          begin
            j := Qry.FieldIndex[FQSelect.Fields[pbd^[i].FieldNo - 1].Name];
            if (j > -1) then
              if (State in [dsEdit, dsInsert]) and (pbd^[i].BlobID.gds_quad_high = 0) and
                (pbd^[i].UpdateTransaction = Qry.Transaction) then
                begin
                  TFriendFieldStream(pbd^[i]).ReplaceBlobID(Qry.Fields[j].AsQuad);
                end
              else if not EqualQuads(Qry.Fields[j].AsQuad, pbd^[i].BlobID) then
                begin
                  if (RefreshTransactionKind = tkUpdateTransaction) and (Qry.Fields[j].ServerSQLSubType = 1) and
                    Database.IsFirebirdConnect and (Database.ServerMajorVersion >= 2)
                    and (pbd^[i].BlobID.gds_quad_high = 0) and (Qry.Fields[j].AsQuad.gds_quad_high = 0) then
                    begin
                      // Is decoded blob
                      TFIBBlobStream(pbd^[i]).CloseBlob;
                      pbd^[i].DeInitialize;
                      pbd^[i].Transaction := UpdateTransaction;
                      pbd^[i].BlobID := Qry.Fields[j].AsQuad;
                      pbd^[i].DoSeek(0, soFromBeginning, nil);
                    end
                  else
                    begin
                      pbd^[i].Free;
                      pbd^[i] := nil;
                    end
                end
          end;
    end;

  if Assigned(FAfterFetchRecord) then
    FAfterFetchRecord(Qry, RecordNumber, StopFetching);
  if StopFetching then
    begin
      Inc(FRecordCount);
      Abort;
    end;
end;

procedure TFIBCustomDataSet.InitDataSetSchema;
var
  i, C: Integer;
  rdl: Integer;
  qda: TFIBXSQLDA;

  FieldBufSize: Integer;
  SeparateString: Boolean;
  fi: PFIBFieldDescr;
  ColumnSqlType: Integer;
  ColumnSqlSubType: Short;
  StrIndex: Integer;
  atf: TFIBAddedFieldType;

begin
  rdl := RecordDataLength(FQSelect.Current.Count);
  FRecordSize := rdl; // (1)
  FBlockReadSize := rdl - DiffSizesRecData;
  FStringFieldCount := 0;

  qda := QSelect.Current;
  // Load up the fields
  C := qda.Count - 1;
  FFieldDescrList.Capacity := C + 1;
  FRecordFieldCount := FFieldDescrList.Capacity;

  for i := 0 to C do
    begin
      with qda[i].Data^ do
        begin
          ColumnSqlType := SQLType and (not 1);
          ColumnSqlSubType := SqlSubType;
          SeparateString := false;
          StrIndex := -1;
          case ColumnSqlType of
            SQL_FLOAT: FieldBufSize := SizeOf(Single);
            SQL_DOUBLE, SQL_D_FLOAT: FieldBufSize := SizeOf(Double);
            SQL_SHORT:
              begin
                FieldBufSize := SizeOf(Short)
              end;
            SQL_LONG:
              begin
                FieldBufSize := SizeOf(Integer)
              end;
            SQL_TIMESTAMP: FieldBufSize := SizeOf(TTimeStamp);
            SQL_TYPE_DATE, SQL_TYPE_TIME: FieldBufSize := SizeOf(Integer);
            SQL_INT64:
              begin
                if (sqlscale = 0) then
                  FieldBufSize := SizeOf(Int64)
                else if (sqlscale >= -4) or (psSQLINT64ToBCD in PrepareOptions) then
                  FieldBufSize := SizeOf(Int64)
                else
                  FieldBufSize := SizeOf(Int64);
              end;
            SQL_VARYING, SQL_TEXT:
              begin
                FieldBufSize := sqllen;
                if not Database.NeedUnicodeFieldTranslation(Byte(ColumnSqlSubType)) and
                  (Byte(ColumnSqlSubType) in Database.UnicodeCharSets) then
                  if not IsSysField(qda[i].SqlName) or not Database.ReturnDeclaredFieldSize then
                    FieldBufSize := FieldBufSize div Database.BytesInUnicodeChar
                      (ColumnSqlSubType);

                if (FieldDefs[i].DataType in [ftGuid]) or StringInArray(qda[i].SqlName, ['DB_KEY', 'RDB$DB_KEY']) then
                  SeparateString := false
                else
                  SeparateString := (FieldBufSize > 20) or (Byte(ColumnSqlSubType) = OCTETS_CHARSET_ID);
                // ^^^ Nod separate

                if SeparateString then
                  begin
                    StrIndex := FStringFieldCount;
                    Inc(FStringFieldCount);
                  end;
              end;
            else
              FieldBufSize := sqllen;
          end;
          case FieldDefs[i].DataType of
            ftGuid: atf := atfGuidField;
            ftWideString: atf := atfWideStringField;
            else
              atf := atfStandard
          end;
          // a type code and a size from sqllen
          FFieldDescrList.Add(Short(ColumnSqlType and (not 1)), sqlscale, Short(FieldBufSize),
            SQLType and 1 = 1, StringInArray(qda[i].SqlName, ['DB_KEY', 'RDB$DB_KEY']), SeparateString, atf);
        end;
      fi := FFieldDescrList[i];
      fi^.fdSubType := ColumnSqlSubType;
      fi^.fdRelationTable := qda[i].RelationName;
      fi^.fdRelationField := qda[i].SqlName;
      fi^.fdTableAlias := QSelect.TableAliasForField(i);

      if fi^.fdIsSeparateString then
        fi^.fdStrIndex := StrIndex
      else
        begin
          fi^.fdStrIndex := -1;
          fi^.fdDataOfs := FRecordSize;
          Inc(FRecordSize, FieldBufSize);
          Inc(FBlockReadSize, FieldBufSize);
        end;
    end;

  FStreamsCacheOffset := FBlockReadSize;
  for i := 0 to C do
    begin
      fi := FFieldDescrList[i];
      if fi^.fdIsSeparateString then
        begin
          fi^.fdDataOfs := FRecordSize;
          Inc(FRecordSize, fi^.fdDataSize + SizeOf(Integer)); // LengthExp
        end;
    end;
end;

(*
  * Read the record from FQSelect.Current into the cache (temporary file)
  * Then write it to the record buffer.
*)

procedure TFIBCustomDataSet.FetchCurrentRecordToBuffer(Qry: TFIBQuery; RecordNumber: Integer; Buffer: TRecordBuffer);
begin
  if RecordNumber > -1 then
    begin
      FetchRecordToCache(Qry, RecordNumber);
      ReadRecordCache(RecordNumber, Buffer, false);
    end
  else
    InitDataSetSchema;
end;

function TFIBCustomDataSet.GetActiveBuf: TRecordBuffer;
begin
  case State of
    dsCalcFields: Result := TRecordBuffer(CalcBuffer)
    else
      if not FOpen then
        Result := nil
      else if IsEmpty and (State <> dsInsert) then
        Result := nil
      else
        Result := TRecordBuffer(ActiveBuffer);
  end;
end;

function TFIBCustomDataSet.CachedUpdateStatus: TFIBCachedUpdateStatus;
begin
  if Active then
    if GetActiveBuf <> nil then
      Result := TFIBCachedUpdateStatus(PFIBRecordData(GetActiveBuf)^.rdFlags and 7)
    else
      Result := cusUnmodified
  else
    Result := cusUnmodified;
end;

function TFIBCustomDataSet.GetDatabase: TFIBDatabase;
begin
  Result := FBase.Database;
end;

function TFIBCustomDataSet.GetDBHandle: PISC_DB_HANDLE;
begin
  Result := FBase.DBHandle;
end;

function TFIBCustomDataSet.GetDeleteSQL: TStrings;
begin
  Result := FQDelete.SQL;
end;

function TFIBCustomDataSet.GetInsertSQL: TStrings;
begin
  Result := FQInsert.SQL;
end;

function TFIBCustomDataSet.GetParams: TFIBXSQLDA;
begin
  Result := FQSelect.Params;
end;

function TFIBCustomDataSet.GetRefreshSQL: TStrings;
begin
  Result := FQRefresh.SQL;
end;

function TFIBCustomDataSet.GetSelectSQL: TStrings;
begin
  Result := FQSelect.SQL;
end;

function TFIBCustomDataSet.GetStatementType: TFIBSQLTypes;
begin
  Result := FQSelect.SQLType;
end;

function TFIBCustomDataSet.GetUpdateSQL: TStrings;
begin
  Result := FQUpdate.SQL;
end;

function TFIBCustomDataSet.GetTransaction: TFIBTransaction;
begin
  Result := FBase.Transaction;
end;

function TFIBCustomDataSet.GetTRHandle: PISC_TR_HANDLE;
begin
  Result := FBase.TRHandle;
end;

procedure TFIBCustomDataSet.InternalDeleteRecord(Qry: TFIBQuery; Buff: Pointer);
var
  NeedDeleteFromCache: Boolean;

begin
  if Qry.SQL.Count > 0 then
    if Qry.SQL[0] = SNoAction then
      Exit;
  AutoStartUpdateTransaction;
  ExecUpdateObjects(ukDelete, Buff, oeBeforeDefault);
  if not EmptyStrings(Qry.SQL) then
  begin
    SetQueryParams(Qry, Buff);
    if not Qry.Prepared then
      Qry.Prepare;
    Qry.ExecQuery;
    if Qry.Open then
      Qry.Next;
    FHaveUncommitedChanges := True;
  end;
  ExecUpdateObjects(ukDelete, Buff, oeAfterDefault);
  if poRefreshAfterDelete in Options then
  begin
    NeedDeleteFromCache := not RefreshAppliedRow(Buff);
  end
  else
    NeedDeleteFromCache := True;

  if NeedDeleteFromCache then
    PFIBRecordData(Buff)^.rdFlags := Byte(cusDeletedApplied);

  WriteRecordCache(PFIBRecordData(Buff)^.rdRecordNumber, Buff);
  if not FCachedUpdates then
    AutoCommitUpdateTransaction;
end;

{$DEFINE FIB_IMPLEMENT}
{$I FIBDataSetLocate.inc}
// ^^^^InternalLocate implement
{$UNDEF FIB_IMPLEMENT}

procedure TFIBCustomDataSet.CheckDataFields(FieldList: TList; const CallerProc: string);
var
  i: TFIBListIndex;
begin
  if FieldList.Count = 0 then
    FIBError(feFieldListEmpty, [CmpFullName(Self) + '.' + CallerProc])
  else
    for i := 0 to FieldList.Count - 1 do
      begin
        if TField(FieldList[i]).FieldKind <> fkData then
          FIBError(feCantUseField, [CmpFullName(Self) + '.' + CallerProc, TField(FieldList[i]).FieldName])
      end;
end;

function TFIBCustomDataSet.InternalLocateForLimCache(const KeyFields: string;
  const KeyValues: array of Variant; Options: TFIBExtLocateOptions;
  LocateKind: TFIBLocateKind = lkStandard; aQLocate: TFIBQuery = nil): Boolean;
var
  fl: TFIBList;
  LocateQuery: TFIBQuery;
  LocateWhere: string;
  FN, ParName: string;
  i: NativeInt;
  R: Integer;
begin
  fl := TFIBList.Create;
  DisableControls;
  DisableScrollEvents;
  if aQLocate = nil then
    LocateQuery := CreateInternalQuery('QLocate')
  else
    LocateQuery := aQLocate;
  try
    GetDataSetFieldList(Self, fl, KeyFields);
    CheckDataFields(fl, 'LocateForPartialCache');
    if Length(KeyValues) < fl.Count then
      raise EVariantBadIndexError.Create(SVarArrayBounds);
    LocateQuery.Database := Database;
    LocateQuery.Transaction := Transaction;
    LocateWhere := '';
    for i := 0 to Pred(fl.Count) do
      begin
        FN := FieldNameForSQL(TableAliasForField(TField(fl.List^[i]).FieldName),
          GetRelationFieldName(TField(fl.List^[i])));

        if i > 0 then
          LocateWhere := LocateWhere + ' and ';
        case TField(fl.List^[i]).DataType of
          ftString, ftFixedChar, ftWideString:
            begin
              if eloCaseInsensitive in Options then
                begin
                  if VarIsNull(KeyValues[i]) then
                    begin
                      ParName := '?' + FormatIdentifier(3, LocateParamPrefix + TField(fl.List^[i]).FieldName)
                    end
                  else
                    begin
                      ParName := 'UPPER( @' + LocateParamPrefix + TField(fl.List^[i]).FieldName + '%# )';
                      FN := 'UPPER(' + FN + ')'
                    end;
                end
              else
                if VarIsNull(KeyValues[i]) then
                  ParName := '?' + FormatIdentifier(3, LocateParamPrefix + TField(fl.List^[i]).FieldName)
                else
                  ParName := '@' + LocateParamPrefix + TField(fl.List^[i]).FieldName + '%# ';
              if eloPartialKey in Options then
                LocateWhere := LocateWhere + '(' + FN + ' starting with ' + ParName + ')'
              else if eloWildCards in Options then
                LocateWhere := LocateWhere + '(' + FN + ' like ' + ParName + ')'
              else
                LocateWhere := LocateWhere + '(' + FN + '=' + ParName + ')'
            end;
          else
            LocateWhere := LocateWhere + '(' + FN + '=?' + FormatIdentifier(3, LocateParamPrefix + TField(fl.List^[i])
              .FieldName) + ')';
        end
      end;

    case LocateKind of
      lkStandard: LocateQuery.SQL.Text := AddToWhereClause(QSelect.SQL.Text, LocateWhere);
      lkNext:
        begin
          LocateQuery.SQL.Text := AddToWhereClause(FQSelectPart.SQL.Text, LocateWhere);
        end;
      lkPrior:
        begin
          LocateQuery.SQL.Text := AddToWhereClause(FQSelectDescPart.SQL.Text, LocateWhere);
        end;
    end;

    if Assigned(Database) and Database.IsFirebirdConnect then
      begin
        LocateQuery.SQL.Text := SetFirstClause(LocateQuery.SQL.Text, 1);
      end;
    AssignSQLObjectParams(LocateQuery, [Self]);
    for i := 0 to Pred(fl.Count) do
      begin
        if Length(KeyValues) > i then
          LocateQuery.Params.ByName[LocateParamPrefix + TField(fl.List^[i]).FieldName].Value := KeyValues[i]
      end;
    R := (FCacheModelOptions.FBufferChunks div 2) + 1;
    if aQLocate = nil then
      begin
        Result := RefreshAround(LocateQuery, R);
        if Result then
          Resync([rmCenter]);
      end
    else
      with aQLocate do
        begin
          // From Lookup
          Close;
          Params.AssignValues(FQSelect.Params);
          ExecQuery;
          Next;
          Result := not Eof;
        end;
  finally
    fl.Free;
    EnableScrollEvents;
    EnableControls;
    if aQLocate = nil then
      LocateQuery.Free
  end;
end;

procedure TFIBCustomDataSet.CallBackBlobWrite(BlobSize: Integer; BytesProcessing: Integer; var Stop: Boolean);
begin
  if (GlobalContainer <> nil) then
    GlobalContainer.DoOnWriteBlobField(TBlobField(FWritingBlob), BlobSize, BytesProcessing, Stop);
  if Assigned(FOnBlobFieldWrite) then
    begin
      FOnBlobFieldWrite(TBlobField(FWritingBlob), BlobSize, BytesProcessing, Stop);
    end
end;

function TFIBCustomDataSet.StreamFieldCount: Integer;
begin
  Result := BlobFieldCount + FArrayFieldCount;
end;

// Index of the stream slot of Field in a record buffer, -1 when it has none
function TFIBCustomDataSet.FieldStreamIndex(Field: TField): Integer;
begin
  if Field.IsBlob then
    Result := Field.Offset
{$IFDEF SUPPORT_ARRAY_FIELD}
  else if Field is TFIBArrayField then
    Result := TFIBArrayField(Field).FStreamIndex
{$ENDIF}
  else
    Result := -1;
end;

procedure TFIBCustomDataSet.UpdateFieldStreams(Buff: Pointer;
  Operation: TFIBUpdateFieldStreams; ClearModified, ForceWrite: Boolean;
  Field: TField = nil);
var
  i: Integer;
  Streams: PFIBFieldStreamArray;
  SwapTableName, SwapFieldName: string;
  SwapKeyValues: TFIBVariantArray;

  function FillSwapInfo(Field: TField): Boolean;
  begin
    with Database.BlobSwapSupport do
      if not Active or (Length(SwapDirectory) = 0) then
        begin
          Result := false;
          Exit;
        end;
    Result := GetRecordFieldInfo(Field, SwapTableName, SwapFieldName, SwapKeyValues);
  end;

  procedure UpdateFieldStream(Field: TField);
  var
    Index: Integer;
    Stream: TFIBFieldStream;
  begin
    Index := FieldStreamIndex(Field);
    if Index < 0 then
      Exit;
    Stream := Streams^[Index];
    if Stream = nil then
      Exit;
    case Operation of
      ufsPost:
        begin
          if (Stream is TFIBBlobStream) and FillSwapInfo(Field) then
            with TFIBBlobStream(Stream) do
              begin
                TableName := SwapTableName;
                FieldName := SwapFieldName;
                RecordKeyValues := SwapKeyValues;
              end;
          FWritingBlob := Field;
          try
            Stream.DoFinalize(ClearModified and (Stream.BlobID.gds_quad_high <> 0), ForceWrite, CallBackBlobWrite);
          finally
            FWritingBlob := nil;
          end;
        end;
      ufsCancel: Stream.Cancel;
      ufsClearOldValue: Stream.FreeOldBuffer;
    end;
    with PFIBRecordData(Buff)^.rdFields[Field.FieldNo] do
      begin
        fdIsNull := Stream.Size = 0;
        if fdIsNull and (Stream.BlobID.gds_quad_high = 0) then
          Stream.BlobID := NullQUID;
      end;
    PISC_QUAD(PAnsiChar(Buff) + FFieldDescrList[Field.FieldNo - 1].fdDataOfs)^:= Stream.BlobID;
  end;

begin
  if not Assigned(Buff) or (StreamFieldCount = 0) then
    Exit;
  Streams := PFIBFieldStreamArray(PAnsiChar(Buff) + FStreamsBufferOffset);
  if Field = nil then
    for i := 0 to FieldCount - 1 do
      UpdateFieldStream(Fields[i])
  else
    UpdateFieldStream(Field);
end;

procedure TFIBCustomDataSet.InternalPostRecord(Qry: TFIBQuery; Buff: Pointer);
begin
  if Qry = QInsert then
    ExecUpdateObjects(ukInsert, Buff, oeBeforeDefault)
  else
    ExecUpdateObjects(ukModify, Buff, oeBeforeDefault);
  CheckDataSetOpen(' continue post ');
  if not EmptyStrings(Qry.SQL) and (Qry.SQL[0] <> SNoAction) then
  begin
    AutoStartUpdateTransaction;
    SetQueryParams(Qry, Buff);
    if Qry.Open then
      Qry.Close;
    if not Qry.Prepared then
      Qry.Prepare;
    Qry.ExecQuery;
    FHaveUncommitedChanges := True;
    if Qry.SQLType in [SQLSelect, SQLExecProcedure, SQLSelectForUpdate] then
    begin
      WriteRecordCache(PFIBRecordData(Buff)^.rdRecordNumber, Buff);
      InternalRefreshRow(Qry, Buff);
    end;
  end;
  if Qry = QInsert then
  begin
    if Assigned(FBlobsUpdate) and (FBlobsUpdate.Active) then
      FBlobsUpdate.KindUpdate := ukInsert;
    ExecUpdateObjects(ukInsert, Buff, oeAfterDefault)
  end
  else
  begin
    if Assigned(FBlobsUpdate) and (FBlobsUpdate.Active) then
      FBlobsUpdate.KindUpdate := ukModify;
    ExecUpdateObjects(ukModify, Buff, oeAfterDefault);
  end;
  PFIBRecordData(Buff)^.rdFlags := Byte(cusUnmodified);
  SetModified(False);
  WriteRecordCache(PFIBRecordData(Buff)^.rdRecordNumber, Buff);
  if not CachedUpdates then
  begin
    // The old values are those of the posted row, also without a refresh
    SaveOldBuffer(Buff);
    AutoCommitUpdateTransaction;
  end;

  if not EmptyStrings(FQRefresh.SQL) and (poRefreshAfterPost in Options) and
    (CacheModelOptions.CacheModelKind = cmkStandard) then
  begin
    DoBeforeRefresh;

    if RefreshAppliedRow(Buff) and (StreamFieldCount > 0) then
    begin
      UpdateFieldStreams(Buff, ufsClearOldValue, False, False);
      if CachedUpdates then
        UpdateFieldStreams(Buff, ufsCheckIsNull, True, False)
      else
        UpdateFieldStreams(Buff, ufsPost, True, False);
      WriteRecordCache(PFIBRecordData(Buff).rdRecordNumber, Buff);
    end;

    DoAfterRefresh;
  end;
  UpdateFieldStreams(Buff, ufsClearOldValue, False, False);
end;

// The refresh after a write: while the write is not committed, only UpdateTransaction sees it
function TFIBCustomDataSet.RefreshAppliedRow(Buff: TRecordBuffer): Boolean;
var
  RefreshTransaction: TFIBTransaction;
begin
  RefreshTransaction := FQRefresh.Transaction;
  if (UpdateTransaction <> nil) and UpdateTransaction.InTransaction then
    FQRefresh.Transaction := UpdateTransaction;
  try
    Result := InternalRefreshRow(FQRefresh, Buff);
  finally
    FQRefresh.Transaction := RefreshTransaction;
  end;
end;

function TFIBCustomDataSet.InternalRefreshRow(Qry: TFIBQuery; Buff: TRecordBuffer): Boolean;
var
  iCurScreenState: Integer;
begin
  Include(FRunState, drsInRefreshRow);
  ChangeScreenCursor(iCurScreenState);
  Result := false;
  try
    if Buff = nil then
      Exit;
    if not EmptyStrings(Qry.SQL) and (Active) then
      begin
        if not FCachedUpdates and (CacheModelOptions.CacheModelKind = cmkStandard) then
          SaveOldBuffer(Buff);
        if not(Qry.Open or Qry.ProcExecuted) then
          begin
            SetQueryParams(Qry, Buff);
            PrepareQuery(skRefresh);
            if Qry.OnlySrvParams.Count > 0 then
              SetQueryParams(Qry, Buff); // for params in macro
            if (poStartTransaction in Options) and not Qry.Transaction.InTransaction then
              Qry.Transaction.StartTransaction;
            Qry.ExecQuery;
          end;
        if Qry.Open or Qry.ProcExecuted then
          with PFIBRecordData(Buff)^ do
            try
              if (Qry.SQLType = SQLExecProcedure) or (Qry.Next <> nil) then
                begin
                  FetchCurrentRecordToBuffer(Qry, PFIBRecordData(Buff)^.rdRecordNumber, Buff);
                  Result := True;
                end
              else if poRefreshDeletedRecord in Options then
                begin
                  if (CacheModelOptions.CacheModelKind = cmkStandard) then
                    begin
                      Inc(FLockResync);
                      try
                        CacheDelete;
                      finally
                        Dec(FLockResync);
                      end;
                      DoAfterRefresh;
                    end;
                end;
            finally
              Qry.Close;
            end;
        UpdateFieldStreams(Buff, ufsCheckIsNull, false, false);
      end
    else if RecordCount > 0 then
      FIBError(feCannotRefresh, [CmpFullName(Self)]);
  finally
    Exclude(FRunState, drsInRefreshRow);
    RestoreScreenCursor(iCurScreenState);
  end;
end;

procedure TFIBCustomDataSet.InternalRevertRecord(RecordNumber: Integer; WithUnInserted: Boolean);
var
  pRecBuff: TRecordBuffer;
begin
  pRecBuff := FRecordsCache.pRecBuff(RecordNumber + 1);
  case TFIBCachedUpdateStatus(PFIBSavedRecordData(pRecBuff)^.rdFlags and 7) of
    cusInserted:
      begin
        TFIBCachedUpdateStatus(PFIBSavedRecordData(pRecBuff)^.rdFlags) := cusUninserted;
        Inc(FDeletedRecords);
      end;
    cusDeleted:
      begin
        TFIBCachedUpdateStatus(PFIBSavedRecordData(pRecBuff)^.rdFlags) := cusUnmodified;
        Dec(FDeletedRecords);
      end;
    cusUninserted:
      if WithUnInserted then
        begin
          TFIBCachedUpdateStatus(PFIBSavedRecordData(pRecBuff)^.rdFlags) := cusInserted;
          Dec(FDeletedRecords);
          Inc(FCountUpdatesPending);
        end;
    cusModified: FRecordsCache.RevertRecord(RecordNumber + 1);
  end;
end;

function TFIBCustomDataSet.GetUpdatesPending: Boolean;
begin
  Result := FCountUpdatesPending > 0;
end;

// The flags of a record as stored in the cache, without the changes of the active buffer
function TFIBCustomDataSet.CachedFlags(RecordNumber: Integer): PByte;
begin
  if FUniDirectional or (FCacheModelOptions.CacheModelKind = cmkLimitedBufferSize) then
    RecordNumber := RecordNumber mod FCacheModelOptions.FBufferChunks;
  Result := @PFIBSavedRecordData(FRecordsCache.pRecBuff(RecordNumber + 1))^.rdFlags;
end;

function TFIBCustomDataSet.CachedStatus(RecordNumber: Integer): TFIBCachedUpdateStatus;
begin
  Result := TFIBCachedUpdateStatus(CachedFlags(RecordNumber)^ and 7);
end;

procedure TFIBCustomDataSet.SetCachedRowApplied(RecordNumber: Integer);
var
  Flags: PByte;
begin
  Flags := CachedFlags(RecordNumber);
  case TFIBCachedUpdateStatus(Flags^ and 7) of
    cusModified, cusInserted: Flags^ := Byte(cusUnmodified);
    cusDeleted: Flags^ := Byte(cusDeletedApplied);
  end;
end;

procedure TFIBCustomDataSet.ClearAppliedMarks;
var
  i: Integer;
  Flags: PByte;
begin
  for i := 0 to FRecordCount - 1 do
  begin
    Flags := CachedFlags(i);
    Flags^ := Byte(Flags^ and not cfAppliedToDatabase);
  end;
end;

procedure TFIBCustomDataSet.CountCachedUpdates;
var
  i: Integer;
begin
  FCountUpdatesPending := 0;
  for i := 0 to FRecordCount - 1 do
    if CachedStatus(i) in [cusModified, cusInserted, cusDeleted] then
      Inc(FCountUpdatesPending);
end;

(*
  A visible record is one that is not truly deleted, and it is also
  listed in the FUpdateRecordTypes set.
*)

function TFIBCustomDataSet.IsVisibleStat(Buffer: TRecordBuffer): Boolean;
begin
  Result := (TFIBCachedUpdateStatus(PFIBRecordData(Buffer)^.rdFlags and 7) in FUpdateRecordTypes) or
    (FCacheModelOptions.CacheModelKind = cmkLimitedBufferSize) or
    (drsInApplyUpdates in FRunState) or (drsInSort in FRunState);
end;

function TFIBCustomDataSet.IsVisible(Buffer: TRecordBuffer): Boolean;
var
  OldState: TDataSetState;
  FR: Integer;
begin
  if drsInMoveRecord in FRunState then
  begin
    Result := True;
    Exit;
  end;

  Result := IsVisibleStat(Buffer);
  FR := PFIBRecordData(Buffer)^.rdRecordNumber + 1;
  if not Result then
    FFilteredCacheInfo.NonVisibleRecords.Add(FR);
  if drsInApplyUpdates in FRunState then
    Exit;
  OldState := State;
  if Filtered and Result then
    try
      SetTempState(dsFilter);
      FCurrentRecord := PFIBRecordData(Buffer)^.rdRecordNumber;
      if Result and Filtered then
      begin
        Include(FRunState, drsInFilterProc);
        if Assigned(FFilterParser) then
          Result := FFilterParser.BooleanResult;
        if Result then
          if Assigned(OnFilterRecord) then
            OnFilterRecord(Self, Result);
      end;
      if Result then
        AddedFilterRecord(Self, Result);
      if not Result then
        FFilteredCacheInfo.NonVisibleRecords.Add(FR)
      else
        FFilteredCacheInfo.NonVisibleRecords.Remove(FR)
    finally
      RestoreState(OldState);
      Exclude(FRunState, drsInFilterProc);
    end;
end;

function LocateOptionsToExtLocateOptions(LocateOptions: TLocateOptions): TFIBExtLocateOptions;
begin
  Result := [];
  if loCaseInsensitive in LocateOptions then
    Include(Result, eloCaseInsensitive);
  if loPartialKey in LocateOptions then
    Include(Result, eloPartialKey);
end;

procedure CastVariantToArray(const KeyValues: Variant; var VarArray: TFIBVariantArray);
begin
  if VarIsArray(KeyValues) then
    VarArray := KeyValues
  else
    begin
      SetLength(VarArray, 1);
      VarArray[0] := KeyValues;
    end;
end;

function TFIBCustomDataSet.Locate(const KeyFields: string; const KeyValues: Variant; Options: TLocateOptions): Boolean;
var
  eOptions: TFIBExtLocateOptions;
  VarArray: TFIBVariantArray;
begin
  CheckActive;
  eOptions := LocateOptionsToExtLocateOptions(Options);
  CastVariantToArray(KeyValues, VarArray);
  case FCacheModelOptions.CacheModelKind of
    cmkStandard: Result := InternalLocate(KeyFields, VarArray, eOptions, True, lkStandard, True);
    else
      Result := InternalLocateForLimCache(KeyFields, VarArray, eOptions);
  end;
end;

function TFIBCustomDataSet.LocateNext(const KeyFields: string; const KeyValues: Variant; Options: TLocateOptions): Boolean;
var
  eOptions: TFIBExtLocateOptions;
begin
  eOptions := LocateOptionsToExtLocateOptions(Options);
  Result := InternalExtLocate(KeyFields, KeyValues, eOptions, lkNext);
end;

function TFIBCustomDataSet.LocatePrior(const KeyFields: string; const KeyValues: Variant; Options: TLocateOptions): Boolean;
// Sister function to Locate
var
  eOptions: TFIBExtLocateOptions;
begin
  eOptions := LocateOptionsToExtLocateOptions(Options);
  Result := InternalExtLocate(KeyFields, KeyValues, eOptions, lkPrior);
end;

function TFIBCustomDataSet.InternalExtLocate(const KeyFields: string;
  const KeyValues: Variant; Options: TFIBExtLocateOptions;
  LocateKind: TFIBLocateKind): Boolean;
var
  VarArray: TFIBVariantArray;
  ForceInFetchedFlag: Boolean;

  function EndOfCache: Boolean;
  begin
    case LocateKind of
      lkNext: Result := Eof;
      lkPrior: Result := Bof;
      else
        Result := True;
    end;
  end;

begin
  Result := EndOfCache;
  if Result then
    begin
      Result := false;
      Exit;
    end;

  CastVariantToArray(KeyValues, VarArray);
  ForceInFetchedFlag := (FCacheModelOptions.CacheModelKind = cmkLimitedBufferSize) and
    not(eloInFetchedRecords in Options);
  if ForceInFetchedFlag then
    Include(Options, eloInFetchedRecords);
  Result := InternalLocate(KeyFields, VarArray, Options, false, LocateKind);
  if not Result and (FCacheModelOptions.FCacheModelKind = cmkLimitedBufferSize) and ForceInFetchedFlag then
    Result := InternalLocateForLimCache(KeyFields, VarArray, Options, LocateKind);
end;

function TFIBCustomDataSet.ExtLocateNext(const KeyFields: string; const KeyValues: Variant; Options: TFIBExtLocateOptions): Boolean;
begin
  Result := InternalExtLocate(KeyFields, KeyValues, Options, lkNext);
end;

function TFIBCustomDataSet.ExtLocatePrior(const KeyFields: string; const KeyValues: Variant; Options: TFIBExtLocateOptions): Boolean;
// Sister function to ExtLocate
begin
  Result := InternalExtLocate(KeyFields, KeyValues, Options, lkPrior);
end;

procedure TFIBCustomDataSet.RefreshFilters;
var
  OldRecno: Integer;
begin
  if csDestroying in ComponentState then
    Exit;
  if Active then
    begin
      CheckBrowseMode;
      if IsEmpty then
        OldRecno := -1
      else
        OldRecno := GetRealRecNo;
      RefreshClientFields(false);
      if GetRealRecNo <> OldRecno then
        First
    end
end;

procedure TFIBCustomDataSet.ChangeScreenCursor(var OldCursor: Integer);
begin
{$IFNDEF NO_GUI}
{$IFDEF C23}
  if Assigned(Database) and Assigned(Database.DoChangeScreenCursor) then
    Database.DoChangeScreenCursor(FSQLScreenCursor, OldCursor)
{$ELSE}
  OldCursor := Screen.Cursor;
  if (FSQLScreenCursor <> crDefault) and (FSQLScreenCursor <> OldCursor) then
    Screen.Cursor := FSQLScreenCursor;
{$ENDIF}
{$ENDIF}
end;

procedure TFIBCustomDataSet.RestoreScreenCursor(const OldCursor: Integer);
{$IFDEF C23}
var
  Dummy: Integer;
{$ENDIF}
begin
{$IFNDEF NO_GUI}
{$IFDEF C23}
  if Assigned(Database) and Assigned(Database.DoChangeScreenCursor) then
    Database.DoChangeScreenCursor(OldCursor, Dummy)
{$ELSE}
  if (FSQLScreenCursor <> crDefault) and (FSQLScreenCursor <> OldCursor) then
    Screen.Cursor := OldCursor;
{$ENDIF}
{$ENDIF}
end;

procedure TFIBCustomDataSet.Prepare; // override;
var
  iCurScreenState: Integer;
  condApplied: Boolean;
begin
  ChangeScreenCursor(iCurScreenState);
  try
    FBase.CheckDatabase;
    StartTransaction;
    FBase.CheckTransaction;
    if (psApplyRepositary in PrepareOptions) and (DataSet_ID <> 0) and (FLoadedDataSet_ID <> FDataSet_ID) then
    begin
      condApplied := Conditions.Applied;
      DataSetInfoCache.LoadDataSetInfo(Self);
      FLoadedDataSet_ID := FDataSet_ID;
      if condApplied then
        Conditions.Apply;
    end;
    if not EmptyStrings(FQSelect.SQL) then
    begin
      if not FQSelect.Open then
        FQSelect.Prepare;
      if (csDesigning in ComponentState) then
      begin
        PrepareQuery(skModify);
        PrepareQuery(FIBDataSet.skInsert);
        PrepareQuery(FIBDataSet.skDelete);
      end;
      FPrepared := True;
      InternalInitFieldDefs;
    end
    else
      FIBError(feEmptyQuery, ['Prepare ' + CmpFullName(Self)]);
  finally
    RestoreScreenCursor(iCurScreenState);
  end;
end;

procedure TFIBCustomDataSet.UnPrepare;
begin
  QSelect.FreeHandle;
  QDelete.FreeHandle;
  QInsert.FreeHandle;
  QUpdate.FreeHandle;
  QRefresh.FreeHandle;
  FPrepared := false
end;

procedure TFIBCustomDataSet.RecordModified(Value: Boolean);
begin
  SetModified(Value);
end;

procedure TFIBCustomDataSet.RevertRecord;
var
  Buff: TRecordBuffer;
  OldStatus: TFIBCachedUpdateStatus;
begin
  CheckDatasetOpen(' revert record ');
  if FCachedUpdates then
    begin
      Buff := GetActiveBuf;
      OldStatus := TFIBCachedUpdateStatus(PFIBRecordData(Buff)^.rdFlags and 7);
      InternalRevertRecord(PFIBRecordData(Buff)^.rdRecordNumber, True);
      ReadRecordCache(PFIBRecordData(Buff)^.rdRecordNumber, Buff, false);
      if IsVisible(Buff) then
        begin
          GetRecordCalcFields(Buff);
          DataEvent(deRecordChange, 0);
        end
      else
        begin
          SetCurrentRecord(ActiveRecord);
          Resync([]);
        end;
      if OldStatus in [cusModified, cusInserted, cusDeleted] then
        Dec(FCountUpdatesPending);
    end;
end;

procedure TFIBCustomDataSet.SaveOldBuffer(Buffer: TRecordBuffer);
var
  R: Integer;
begin
  if Assigned(Buffer) then
    begin
      case FCacheModelOptions.CacheModelKind of
        cmkStandard:
          begin
            FRecordsCache.SaveOldBuffer(PFIBRecordData(Buffer)^.rdRecordNumber + 1);
            if FCachedUpdates then
              FRecordsCache.SaveToChangeLog(PFIBRecordData(Buffer)^.rdRecordNumber + 1);
          end;
        cmkLimitedBufferSize:
          begin
            R := (PFIBRecordData(Buffer)^.rdRecordNumber + 1) mod FCacheModelOptions.FBufferChunks;
            if R = 0 then
              R := FCacheModelOptions.FBufferChunks;
            FRecordsCache.SaveOldBuffer(R);
          end;

      end;
    end;
end;

procedure TFIBCustomDataSet.SetDatabase(Value: TFIBDatabase);
begin
  // Check that the dataset is closed
  CheckDatasetClosed(' change database ');
  // Unset the database property of all owned components
  LiveChangeDatabase(Value)
end;

procedure TFIBCustomDataSet.LiveChangeDatabase(Value: TFIBDatabase);
// internal use
begin
  FQDelete.Database := Value;
  FQInsert.Database := Value;
  FQRefresh.Database := Value;
  FQSelect.Database := Value;
  FQUpdate.Database := Value;

  if FBase.Database <> Value then
    begin
      FBase.Database := Value;
      if Assigned(Value) and Assigned(Value.DefaultUpdateTransaction) then
        begin
          if not(Assigned(UpdateTransaction) and (UpdateTransaction <> Transaction))
            and not CmpInLoadedState(Self) and not CmpInLoadedState(Value) then
            UpdateTransaction := Value.DefaultUpdateTransaction
        end;
    end;
end;

procedure TFIBCustomDataSet.SetDeleteSQL(Value: TStrings);
begin
  FQDelete.SQL.Assign(Value);
end;

procedure TFIBCustomDataSet.SetInsertSQL(Value: TStrings);
begin
  FQInsert.SQL.Assign(Value);
end;

type
  TFriendSQLVAR = class(TFIBXSQLVAR);

procedure TFIBCustomDataSet.SetQueryParams(Qry: TFIBQuery; Buffer: Pointer);
var
  L, i, j, pc, pc1: Integer;
  cr, Data: PAnsiChar;
  FN: string;
  st: AnsiString;
  OldBuffer: Pointer;
  fi: PFIBFieldDescr;
  tf: TField;
  cur_param: TFIBXSQLVAR;
  Source_Param: TFIBXSQLVAR;
begin
  if (Buffer = nil) then
    FIBError(feBufferNotSet, [CmpFullName(Self)]);
  with PFIBRecordData(Buffer)^ do
    begin
      if rdRecordNumber < 0 then
        Exit;
      if (State = dsInsert) then
        OldBuffer := Buffer
      else
        case FCacheModelOptions.FCacheModelKind of
          cmkStandard:
            begin
              if UniDirectional then
                OldBuffer := FRecordsCache.OldBuffer
                  ((rdRecordNumber mod FCacheModelOptions.FBufferChunks) + 1) - DiffSizesRecData
              else
                OldBuffer := FRecordsCache.OldBuffer(rdRecordNumber + 1) - DiffSizesRecData
            end
          else
            OldBuffer := FRecordsCache.OldBuffer
              ((rdRecordNumber mod FCacheModelOptions.FBufferChunks) + 1) - DiffSizesRecData;
        end;

      pc := Qry.Params.Count;
      pc1 := pc + Qry.OnlySrvParams.Count;
      i := 0;
      while i < pc1 do
        begin
          if i < pc then
            cur_param := Qry.Params[i]
          else
            cur_param := Qry.FindParam(Qry.OnlySrvParams[i - pc]);
          Inc(i);
          if cur_param = nil then
            Continue;
          FN := cur_param.Name;
          if IsOldParamName(FN) then
            begin
              FN := FastCopy(FN, 5, MaxInt);
              cr := OldBuffer;
            end
          else if IsNewParamName(FN) then
            begin
              FN := FastCopy(FN, 5, MaxInt);
              cr := Buffer;
            end
          else if IsMasParamName(FN) and (DataSource <> nil) and (DataSource.DataSet <> nil) then
            begin
              FN := FastCopy(FN, 5, MaxInt);
              tf := DataSource.DataSet.FindField(FN);
              if tf <> nil then
                begin
                  cur_param.Value := tf.Value;
                end;
              Continue;
            end
          else
            cr := Buffer;

          tf := Self.FN(FN);
          if Assigned(tf) and (tf.FieldKind = fkData) then
            j := tf.FieldNo
          else
            j := FQSelect.FieldIndex[FN] + 1;

          if (Qry <> FQSelect) then
            begin
              if j = 0 then
                begin
                  // if field 'fn' don't exist
                  Source_Param := Params.ByName[FN];
                  if Source_Param <> nil then
                    cur_param.Assign(Source_Param)
                end
              else if (Qry = FQRefresh) and (DataSource <> nil) then
                begin
                  Source_Param := Params.ByName[cur_param.Name];
                  if (Source_Param <> nil) then
                    begin
                      cur_param.Assign(Source_Param);
                      Continue
                    end;
                end;
            end;

          if (j > 0) then
            with PFIBRecordData(cr)^ do
              if rdFields[j].fdIsNull then
                cur_param.IsNull := True
              else
                begin
                  fi := FFieldDescrList[j - 1];

                  if cur_param.IsNull then
                    cur_param.IsNull := false;

                  Data := cr + fi^.fdDataOfs;
                  case fi^.fdDataType of
                    SQL_TEXT, SQL_VARYING:
                      begin
                        if fi^.fdIsDBKey then
                          begin
                            SetString(st, Data, fi^.fdDataSize);
                            cur_param.Data^.SQLType := SQL_TEXT or (cur_param.Data^.SQLType and 1);
                            cur_param.Data^.sqllen := fi^.fdDataSize;
                            FIBAlloc(cur_param.Data^.sqldata, 0, fi^.fdDataSize + 1);
                            Move(st[1], cur_param.Data^.sqldata^, fi^.fdDataSize);
                          end
                        else
                          case fi^.fdAddedFields of
                            atfGuidField: cur_param.AsGuid := PGuid(Data)^;
                            else
                              if fi^.fdIsSeparateString then
                                begin
                                  L := PInteger(Data)^;
                                  Inc(Data, SizeOf(Integer));
                                end
                              else
                                L := Integer(Q_StrLen(Data));

                              if L > fi^.fdDataSize then
                                L := fi^.fdDataSize;
                              SetString(st, Data, L);
                              if L = 0 then
                                TFriendSQLVAR(cur_param).SetAsStrData(L, '')
                              else
                                TFriendSQLVAR(cur_param).SetAsStrData(L, st[1]);
                          end;
                      end;
                    SQL_FLOAT: cur_param.AsDouble := PSingle(Data)^;
                    SQL_DOUBLE, SQL_D_FLOAT: cur_param.AsDouble := PDouble(Data)^;
                    SQL_SHORT:
                      if fi^.fdDataScale < 0 then
                        cur_param.AsDouble := PShort(Data)^ / E10[-fi^.fdDataScale]
                      else
                        cur_param.AsLong := PShort(Data)^;
                    SQL_LONG:
                      if fi^.fdDataScale < 0 then
                        cur_param.AsDouble := PLong(Data)^ / E10[-fi^.fdDataScale]
                      else
                        cur_param.AsLong := PLong(Data)^;
                    SQL_INT64:
                      begin
                        if (fi^.fdDataScale >= -4) or (psSQLINT64ToBCD in PrepareOptions) then
                          begin
                            cur_param.AsInt64 := PInt64(Data)^;
                            cur_param.Scale := fi^.fdDataScale;
                          end
                        else
                          cur_param.AsDouble := PDouble(Data)^;
                      end;
                    SQL_BLOB, SQL_ARRAY, SQL_QUAD:
                      begin
                        if tf <> nil then
                          UpdateFieldStreams(Buffer, ufsPost, false, false, tf);
                        cur_param.AsQuad := PISC_QUAD(Data)^;
                      end;
                    SQL_TYPE_DATE:
                      begin
                        cur_param.AsTimeStamp := StdFuncs.TimeStamp(PInt(Data)^, 0);
                      end;
                    SQL_TYPE_TIME:
                      begin
                        cur_param.AsTimeStamp := StdFuncs.TimeStamp(0, PInt(Data)^);
                      end;
                    SQL_TIMESTAMP: cur_param.AsTimeStamp := MSecsToTimeStamp(PDouble(Data)^);
                    IB_SQL_BOOLEAN, SQL_BOOLEAN: cur_param.AsBoolean := (PByte(Data)^ <> ISC_FALSE);
                    SQL_INT128: cur_param.SetAsInt128(PFB_I128(Data)^, fi^.fdDataScale);
                    SQL_DEC16: cur_param.SetAsDec16(PFB_DEC16(Data)^);
                    SQL_DEC34: cur_param.SetAsDec34(PFB_DEC34(Data)^);
                    SQL_TIME_TZ_EX, SQL_TIMESTAMP_TZ_EX: CacheToTimeZoneParam(cur_param, fi, Data);
                  end;
                end;
        end;
    end;
end;

procedure TFIBCustomDataSet.SetRefreshSQL(Value: TStrings);
begin
  FQRefresh.SQL.Assign(Value);
end;

procedure TFIBCustomDataSet.SetSelectSQL(Value: TStrings);
begin
  if not(csDesigning in ComponentState) then
    CheckDatasetClosed(' change SelectSQL ')
  else
    Close;
  FQSelect.SQL.Assign(Value);
end;

procedure TFIBCustomDataSet.SetUpdateSQL(Value: TStrings);
begin
  FQUpdate.SQL.Assign(Value);
end;

procedure TFIBCustomDataSet.SetTransaction(Value: TFIBTransaction);
begin
  CheckDatasetClosed(' change transaction ');
  LiveChangeTransaction(Value)
end;

procedure TFIBCustomDataSet.LiveChangeTransaction(Value: TFIBTransaction);
// internal use
var
  OnlyRead: Boolean;
begin
  FBase.Transaction := Value;
  OnlyRead := FQSelect.Transaction <> FQDelete.Transaction;
  if Assigned(FQSelect.Transaction) then
    with FQSelect.Transaction do
      begin
        RemoveEvent(DoBeforeStartTransaction, tetBeforeStartTransaction);
        RemoveEvent(DoAfterStartTransaction, tetAfterStartTransaction);
        RemoveEndEvent(DoBeforeEndTransaction, tetBeforeEndTransaction);
        RemoveEndEvent(DoAfterEndTransaction, tetAfterEndTransaction);

        RemoveEvent(DoBeforeStartUpdateTransaction, tetBeforeStartTransaction);
        RemoveEvent(DoAfterStartUpdateTransaction, tetAfterStartTransaction);
        RemoveEndEvent(DoBeforeEndUpdateTransaction, tetBeforeEndTransaction);
        RemoveEndEvent(DoAfterEndUpdateTransaction, tetAfterEndTransaction);
      end;

  FQSelect.Transaction := Value;
  if Assigned(Value) then
    begin
      Value.AddEvent(DoBeforeStartTransaction, tetBeforeStartTransaction);
      Value.AddEvent(DoAfterStartTransaction, tetAfterStartTransaction);

      Value.AddEndEvent(DoBeforeEndTransaction, tetBeforeEndTransaction);
      Value.AddEndEvent(DoAfterEndTransaction, tetAfterEndTransaction);
    end;
  if not OnlyRead then
    begin
      FQRefresh.Transaction := Value;
      FQDelete.Transaction := Value;
      FQInsert.Transaction := Value;
      FQUpdate.Transaction := Value;
      if Assigned(Value) then
        begin
          Value.AddEvent(DoBeforeStartUpdateTransaction, tetBeforeStartTransaction);
          Value.AddEvent(DoAfterStartUpdateTransaction, tetAfterStartTransaction);
          Value.AddEndEvent(DoBeforeEndUpdateTransaction, tetBeforeEndTransaction);
          Value.AddEndEvent(DoAfterEndUpdateTransaction, tetAfterEndTransaction);
        end
    end
  else if FRefreshTransactionKind = tkReadTransaction then
    FQRefresh.Transaction := Value;

end;

procedure TFIBCustomDataSet.SetUpdateRecordTypes(Value: TFIBUpdateRecordTypes);
begin
  FUpdateRecordTypes := Value;
  if Active then
    First;
end;

procedure TFIBCustomDataSet.SetUniDirectional(Value: Boolean);
begin
  CheckDatasetClosed(' change Unidirectional property ');
  FUniDirectional := Value;
end;

function TFIBCustomDataSet.GetWaitEndMasterScroll: Boolean;
begin
  if Assigned(FTimerForDetail) then
    Result := FTimerForDetail.Interval > 0
  else
    Result := false;
end;

procedure TFIBCustomDataSet.SetWaitEndMasterScroll(Value: Boolean);
begin
  if Value then
    begin
      CreateDetailTimer;
      FTimerForDetail.Interval := WaitEndMasterInterval;
      Include(FDetailConditions, dcWaitEndMasterScroll);
    end
  else
    begin
      ForceEndWaitMaster;
      if Assigned(FTimerForDetail) then
        begin
          FTimerForDetail.Free;
          FTimerForDetail := nil;
        end;
      Exclude(FDetailConditions, dcWaitEndMasterScroll);
    end;
end;

function TFIBCustomDataSet.GetDetailConditions: TFIBDetailConditions;
begin
  if Assigned(FTimerForDetail) and (FTimerForDetail.Interval > 0) then
    Include(FDetailConditions, dcWaitEndMasterScroll)
  else
    Exclude(FDetailConditions, dcWaitEndMasterScroll);
  Result := FDetailConditions;
end;

procedure TFIBCustomDataSet.SetDetailConditions(Value: TFIBDetailConditions);
begin
  FDetailConditions := Value;
  if dcWaitEndMasterScroll in FDetailConditions then
    begin
      CreateDetailTimer;
      FTimerForDetail.Interval := WaitEndMasterInterval
    end
  else if Assigned(FTimerForDetail) then
    begin
      FTimerForDetail.Free;
      FTimerForDetail := nil;
    end;
end;

procedure TFIBCustomDataSet.StartTransaction;
begin
  if Database = nil then
    if Transaction <> nil then
      Database := Transaction.DefaultDatabase;
  if Transaction = nil then
    if Database <> nil then
      Transaction := Database.DefaultTransaction;
  if (Transaction <> nil) and not Transaction.Active then
    begin
      if Transaction.DatabaseCount = 0 then
        Transaction.DefaultDatabase := Database;
      if poStartTransaction in Options then
        Transaction.StartTransaction;
    end;
end;

procedure TFIBCustomDataSet.CloseOpen(const DoFetchAll: Boolean);
var
  iCurScreenState: Integer;
  OldDefaultFields: Boolean;
begin
  ChangeScreenCursor(iCurScreenState);
  try
    if Active then
      begin
        // Keep automatic fields alive across the reopen
        OldDefaultFields := HasDefaultFields;
        if OldDefaultFields then
          SetHasDefaultFields(false);
        try
          Close;
          Open;
        finally
          if OldDefaultFields then
            begin
              SetHasDefaultFields(True);
              // Reopen failed: drop the automatic fields left over from the previous cursor
              if not Active then
                DestroyFields;
            end;
        end;
      end
    else
      Open;
    if DoFetchAll then
      FetchAll;
  finally
    RestoreScreenCursor(iCurScreenState);
  end;
end;

procedure TFIBCustomDataSet.OpenByTimer(Sender: TObject);
begin
  Include(FRunState, drsInOpenByTimer);
  try
    DoCloseOpen(Sender);
  finally
    Exclude(FRunState, drsInOpenByTimer);
  end
end;

procedure TFIBCustomDataSet.DoCloseOpen(Sender: TObject);
begin
  if Assigned(FTimerForDetail) then
    FTimerForDetail.Enabled := false;
  DisableControls;
  try
    if not EmptyStrings(SelectSQL) then
      begin
        if (Active or (dcForceOpen in FDetailConditions)) then
          CloseOpen(false)
      end;
  finally
    EnableControls;
    DataEvent(deDataSetScroll, 0);
  end;
end;

procedure TFIBCustomDataSet.SetPrepareOptions(Value: TFIBPrepareOptions);
var
  NeedUpdateFieldsProps: Boolean;
begin
  NeedUpdateFieldsProps := (psApplyRepositary in Value - FPrepareOptions);
  // these options change the field types, so the field definitions are read again
  if not (csReading in ComponentState) and
    (((Value - FPrepareOptions) + (FPrepareOptions - Value)) *
    [psUseBooleanField, psUseGuidField, psSQLINT64ToBCD, psUseLargeIntField] <> []) then
    begin
      CheckDatasetClosed
      ('change psUseBooleanField, psUseGuidField, psSQLINT64ToBCD or psUseLargeIntField' + sLineBreak);
      if Prepared then
        begin
          FPrepareOptions := Value;
          FieldDefs.Clear;
          FieldDefs.Update;
          if NeedUpdateFieldsProps then
            UpdateFieldsProps;
          Exit;
        end;
    end;
  FPrepareOptions := Value;
  if NeedUpdateFieldsProps then
    UpdateFieldsProps
end;

procedure TFIBCustomDataSet.SetRefreshTransactionKind(const Value: TFIBTransactionKind);
begin
  case Value of
    tkReadTransaction: QRefresh.Transaction := Transaction;
    tkUpdateTransaction: QRefresh.Transaction := UpdateTransaction;
  end;
  FRefreshTransactionKind := Value;
end;

procedure TFIBCustomDataSet.SourceChanged;
var
  IsFirstEndWait: Boolean;
begin
  if FMasSourceDisableCount > 0 then
    Exit;
  IsFirstEndWait := (DataSource = nil) or (DataSource.DataSet = nil) or not(DataSource.DataSet is TFIBCustomDataSet) or
    not(drsInOpenByTimer in TFIBCustomDataSet(DataSource.DataSet).FRunState);
  if Assigned(FTimerForDetail) and (FTimerForDetail.Interval > 0) then
    begin
      if IsFirstEndWait then
        begin
          FTimerForDetail.Enabled := false;
          FTimerForDetail.Interval := WaitEndMasterInterval;
          FTimerForDetail.Enabled := True;
        end
      else
        try
          Include(FRunState, drsInOpenByTimer);
          DoCloseOpen(nil);
        finally
          Exclude(FRunState, drsInOpenByTimer);
        end;
    end
  else
    DoCloseOpen(nil)
end;

procedure TFIBCustomDataSet.SourceDisabled;
begin
  if not(dcIgnoreMasterClose in DetailConditions) and Active then
    try
      Close;
    except
      if DataSource.DataSet is TFIBCustomDataSet then
        TFIBCustomDataSet(DataSource.DataSet).CloseCursor;
      raise;
    end;
end;

{ MasterDetails Routines }
procedure TFIBCustomDataSet.DisableMasterSource;
begin
  Inc(FMasSourceDisableCount)
end;

procedure TFIBCustomDataSet.EnableMasterSource;
begin
  Dec(FMasSourceDisableCount)
end;

function TFIBCustomDataSet.MasterSourceDisabled: Boolean;
begin
  Result := FMasSourceDisableCount > 0
end;

procedure TFIBCustomDataSet.SQLChanging(Sender: TObject);
begin
  FAutoUpdateOptions.WhereCondition := '';
  FAutoUpdateOptions.ReadySelectSQL := '';
  if (Sender = QSelect) then
    begin
      FAutoUpdateOptions.UpdateTableName := FAutoUpdateOptions.UpdateTableName;
      if Assigned(FParams) then
        begin
          FreeAndNil(FParams);
        end;

      FSelectSQLTextChanged := True;
      if not(csDesigning in ComponentState) then
        CheckDatasetClosed(' change SelectSQL ')
      else
        Close;
      FieldDefs.Clear;
      FPrepared := false;
    end;
  FHaveRollbackedChanges := False;
  FHaveUncommitedChanges := False;
end;

(*
  * I can "undelete" uninserted records (make them "inserted" again).
  * I can "undelete" cached deleted (the deletion hasn't yet occurred).
*)
procedure TFIBCustomDataSet.Undelete;
var
  Buff: PFIBRecordData;
begin
  CheckDatasetOpen(' undelete ');
  Buff := PFIBRecordData(GetActiveBuf);
  with Buff^ do
    begin
      case TFIBCachedUpdateStatus(rdFlags and 7) of
        cusUninserted:
          begin
            TFIBCachedUpdateStatus(rdFlags) := cusInserted;
            Inc(FCountUpdatesPending);
          end;
        cusDeleted:
          begin
            TFIBCachedUpdateStatus(rdFlags) := cusUnmodified;
            Dec(FCountUpdatesPending);
          end;
        else
          Exit;
      end;
      Dec(FDeletedRecords);

      WriteRecordCache(rdRecordNumber, TRecordBuffer(Buff));
    end;
end;

function TFIBCustomDataSet.UpdateStatus: TUpdateStatus;
var
  CurBuff: PFIBRecordData;
begin
  Result := usUnmodified;
  if not Active then
    Exit;
  CurBuff := PFIBRecordData(GetActiveBuf);
  if CurBuff <> nil then
    with CurBuff^ do
      if (rdFlags and 7) <> Byte(cusUninserted) then
        Result := TUpdateStatus(rdFlags and 7)
      else
        Result := usDeleted;
end;

function TFIBCustomDataSet.IsSequenced: Boolean;
begin
  if (CacheModelOptions.CacheModelKind <> cmkStandard) then
    Result := False
  else
  begin
    Result := Assigned(FQSelect) and FQSelect.Eof and (not Filtered or (FRecordCount = 0)) and not UniDirectional;
    if not Result then
      if not Filtered or not(poVisibleRecno in Options) then
        Result := FAllRecordCount <> 0
      else
        Result := AllFetched
  end;
end;

procedure TFIBCustomDataSet.ReadRecordCache(RecordNumber: Integer; Buffer: TRecordBuffer; ReadOldBuffer: Boolean; Shift: Integer = 0);
var
  OldBuf: TRecordBuffer;
  PrRecordNumber: Integer;
begin
  PrRecordNumber := RecordNumber + Shift;
  if FUniDirectional or (FCacheModelOptions.CacheModelKind = cmkLimitedBufferSize) then
    RecordNumber := RecordNumber mod FCacheModelOptions.FBufferChunks;
  if RecordNumber >= 0 then
    begin
      PInteger(Buffer)^ := PrRecordNumber;
      if FCalcFieldsOffset <> FRecordBufferSize then
        FillChar(Buffer[FCalcFieldsOffset], FRecordBufferSize - FCalcFieldsOffset, 0);
      if ReadOldBuffer then
        begin
          OldBuf := FRecordsCache.OldBuffer(RecordNumber + 1);
          Move(OldBuf[0], Buffer[DiffSizesRecData], FRecordBufferSize - DiffSizesRecData);
        end
      else
        begin
          Inc(Buffer, DiffSizesRecData);
          FRecordsCache.ReadRecordBuffer(RecordNumber + 1, Buffer, false);
        end;
    end;
end;

procedure TFIBCustomDataSet.WriteRecordCache(RecordNumber: Integer; Buffer: TRecordBuffer);
begin
  if RecordNumber >= 0 then
    begin
      if FUniDirectional or (FCacheModelOptions.CacheModelKind = cmkLimitedBufferSize) then
        RecordNumber := RecordNumber mod FCacheModelOptions.FBufferChunks;
      Buffer := Buffer + DiffSizesRecData;
      FRecordsCache.WriteRecord(RecordNumber + 1, Buffer, True);
    end;
end;

//
function TFIBCustomDataSet.GetNewBuffer: TRecordBuffer;
begin
  Result := GetActiveBuf;
end;

function TFIBCustomDataSet.GetOldBuffer(aRecordNo: Integer = -1): TRecordBuffer;
var
  buf: TRecordBuffer;
  RecordNo: Integer;
begin
  if aRecordNo = -1 then
    begin
      Result := GetActiveBuf;
      if Result = nil then
        Exit;
      RecordNo := PFIBRecordData(Result)^.rdRecordNumber;
    end
  else
    RecordNo := aRecordNo;
  Result := AllocRecordBuffer;
  PInteger(Result)^ := RecordNo;
  case FCacheModelOptions.FCacheModelKind of
    cmkStandard: buf := FRecordsCache.OldBuffer(RecordNo + 1);
    cmkLimitedBufferSize:
      buf := FRecordsCache.OldBuffer
        ((RecordNo mod FCacheModelOptions.FBufferChunks) + 1);
    else
      Exit;
  end;
  Move(buf[0], Result[DiffSizesRecData], FRecordBufferSize - DiffSizesRecData);
end;

//

function TFIBCustomDataSet.SortInfoIsValid: Boolean;
var
  i, sfc: Integer;
begin
  if VarIsNull(FSortFields) then
    Result := false
  else
    begin
      sfc := SortFieldsCount - 1;
      for i := 0 to sfc do
        if FN(FSortFields[i, 0]) = nil then
          begin
            Result := false;
            Exit;
          end;
      Result := True;
    end;
end;

function TFIBCustomDataSet.IsSortedField(Field: TField; var FieldSortOrder: TFIBSortFieldInfo): Boolean;
var
  FN, tmpStr: string;
  L, i: Integer;
begin
  Result := not VarIsNull(FSortFields);
  if not Result then
    Exit;
  Result := false;
  FN := Field.FieldName;
  L := VarArrayHighBound(FSortFields, 1);
  for i := 0 to L do
    begin
      tmpStr := FSortFields[i, 0];
      Result := tmpStr = FN;
      if Result then
        begin
          FieldSortOrder.FieldName := tmpStr;
          FieldSortOrder.InDataSetIndex := Field.Index;
          FieldSortOrder.InOrderIndex := i + 1;
          FieldSortOrder.Asc := FSortFields[i, 1];
          FieldSortOrder.NullsFirst := FSortFields[i, 2];
          Exit;
        end;
    end;
end;

function TFIBCustomDataSet.SortFieldsCount: Integer;
begin
  Result := 0;
  if VarIsNull(FSortFields) then
    Exit;
  Result := VarArrayHighBound(FSortFields, 1) + 1;
end;

function TFIBCustomDataSet.IsSorted: Boolean;
begin
  Result := SortFieldsCount > 0
end;

function TFIBCustomDataSet.SortFieldInfo(OrderIndex: Integer): TFIBSortFieldInfo;
begin
  if (OrderIndex < 1) or (OrderIndex > SortFieldsCount) then
    begin
      Result.FieldName := 'Unknown';
      Result.InOrderIndex := -1;
      Result.InDataSetIndex := -1;
      Result.Asc := True;
    end
  else
    begin
      Result.FieldName := FSortFields[OrderIndex - 1, 0];
      Result.InDataSetIndex := FBN(Result.FieldName).Index;
      Result.InOrderIndex := OrderIndex;
      Result.Asc := FSortFields[OrderIndex - 1, 1];
      Result.NullsFirst := FSortFields[OrderIndex - 1, 2];
    end;
end;

function TFIBCustomDataSet.SortedFields: string;
var
  i, L: Integer;
begin
  Result := '';
  if VarIsNull(FSortFields) then
    Exit;
  L := VarArrayHighBound(FSortFields, 1);
  for i := 0 to L do
    Result := Result + iifStr(i > 0, ';', '') + FSortFields[i, 0];
end;

function TFIBCustomDataSet.GetFieldOrigin(Fld: TField): string;
var
  TName: string;
  FName: string;
begin
  Result := '';
  if (Fld = nil) then
    Exit;
  if FFieldOriginRule = forNoRule then
    Exit;

  if not Active and (Fld.FieldNo = 0) then
    begin
      if not Prepared then
        Prepare;
      BindFields(True);
    end;
  case FFieldOriginRule of
    forTableAndFieldName:
      begin
        TName := GetRelationTableName(Fld);
        FName := GetRelationFieldName(Fld);
      end;
    forClientFieldName:
      begin
        TName := '';
        FName := Fld.FieldName
      end;
    forTableAliasAndFieldName:
      begin
        TName := TableAliasForField(Fld.FieldName);
        FName := GetRelationFieldName(Fld);
      end;
  end;

  if Length(TName) > 0 then
    Result := TName + '.' + FName
  else if Length(FName) > 0 then
    Result := FName
  else
    Result := ''
end;

function TFIBCustomDataSet.CreateCalcField(FieldClass: TFieldClass; const aName, aFieldName: string; aSize: Integer): TField;
begin
  Result := FieldClass.Create(Self);
  with Result do
    begin
      FieldKind := fkCalculated;
      Size := aSize;
      FieldName := aFieldName;
      Name := aName;
      if HasDefaultFields then
        Include(FRunState, drsForceCreateCalcFields);
      try
        DataSet := Self;
      except
        Exclude(FRunState, drsForceCreateCalcFields);
        raise
      end;
    end;
end;

function TFIBCustomDataSet.CreateLookUpField(FieldClass: TFieldClass;
  const aName, aFieldName: string; aSize: Integer; aLookupDataSet: TDataSet;
  const aKeyFields, aLookupKeyFields, aLookupResultField: string): TField;
begin
  Result := CreateCalcField(FieldClass, aName, aFieldName, aSize);
  with Result do
    begin
      FieldKind := fkLookup;
      LookupDataSet := aLookupDataSet;
      KeyFields := aKeyFields;
      LookupKeyFields := aLookupKeyFields;
      LookupResultField := aLookupResultField
    end;
end;

function TFIBCustomDataSet.IsComputedField(Fld: Variant): Boolean;
var
  Field: TObject;
  t: Integer;
  fi: TFIBFieldInfo;
begin
  Result := false;
  Field := nil;
  t := VarType(Fld);
  case t of
    varInteger, varWord, varLongWord, varInt64: Field := Fields[Fld];
    varOleStr, varString, varUString:
      begin
        Field := FN(Fld);
        if Field = nil then
          Field := FieldDefs.Find(Fld);
      end;
  end;
  if (Field = nil) or ((Field is TField) and (TField(Field).FieldKind <> fkData)) then
    Exit;

  fi := TableInfoCache.GetFieldInfo(Database, GetRelationTableName(Field), GetRelationFieldName(Field), false);
  if fi = nil then
    Exit;
  Result := fi.IsComputed;
end;

function TFIBCustomDataSet.DomainForField(Fld: Variant): string;
var
  Field: TObject;
  t: Integer;
  fi: TFIBFieldInfo;
begin
  Result := '';
  Field := nil;
  t := VarType(Fld);
  case t of
    varInteger, varWord, varLongWord, varInt64: Field := Fields[Fld];
    varOleStr, varString, varUString:
      begin
        Field := FN(Fld);
        if Field = nil then
          Field := FieldDefs.Find(Fld);
      end;

  end;
  if (Field = nil) or ((Field is TField) and (TField(Field).FieldKind <> fkData)) then
    Exit;

  fi := TableInfoCache.GetFieldInfo(Database, GetRelationTableName(Field), GetRelationFieldName(Field), false);
  if fi = nil then
    Exit;
  Result := fi.DomainName;
end;

function TFIBCustomDataSet.FieldByOrigin(const aOrigin: string): TField;
begin
  // First field only
  Result := FieldByOrigin(ExtractWord(1, aOrigin, ['.']), ExtractWord(2, aOrigin, ['.']));
end;

function TFIBCustomDataSet.FieldByOrigin(const TableName, FieldName: string): TField;
var
  i: Integer;
  OriginTableName: string;
  OriginFieldName: string;
begin
  if Assigned(Database) and ((Database.SQLDialect < 3) or Database.UpperOldNames) then
    begin
      if (Length(TableName) > 0) and (TableName[1] <> '"') then
        OriginTableName := FastUpperCase(TableName)
      else
        OriginTableName := TableName;
      if (Length(FieldName) > 0) and (FieldName[1] <> '"') then
        OriginFieldName := FastUpperCase(FieldName)
      else
        OriginFieldName := FieldName
    end
  else
    begin
      OriginTableName := TableName;
      OriginFieldName := FieldName;
    end;
  OriginTableName := CutQuote(OriginTableName);
  OriginFieldName := CutQuote(OriginFieldName);
  for i := 0 to Pred(FieldCount) do
    begin
      if (GetRelationTableName(Fields[i]) = OriginTableName) and (GetRelationFieldName(Fields[i]) = OriginFieldName) then
        begin
          Result := Fields[i];
          Exit
        end;
    end;
  Result := nil;
end;

function TFIBCustomDataSet.ReadySelectText: string;
begin
  if Length(FAutoUpdateOptions.ReadySelectSQL) = 0 then
    begin
      Result := FQSelect.ReadySQLText(false); // SetMacro
      FAutoUpdateOptions.ReadySelectSQL := Result;
    end
  else
    Result := FAutoUpdateOptions.ReadySelectSQL;
end;

function TFIBCustomDataSet.TableAliasForField(const aFieldName: string): string;
var
  fi: PFIBFieldDescr;
  tf: TField;
begin
  if QSelect.Prepared then
    Result := QSelect.TableAliasForFieldByName(aFieldName)
  else
    begin
      tf := FBN(aFieldName);
      if Assigned(tf) and (tf.FieldKind = fkData) and (tf.FieldNo > 0) and (tf.FieldNo <= FFieldDescrList.Capacity) then
        begin
          fi := FFieldDescrList[tf.FieldNo - 1];
          Result := fi^.fdTableAlias
        end
      else
        Result := ''
    end
end;

function TFIBCustomDataSet.SQLFieldName(const aFieldName: string): string;
begin
  Result := QSelect.SQLFieldName(aFieldName);
end;

(*
  * TDataset overrides
*)

procedure TFIBCustomDataSet.DoOnDisableControls(DataSet: TDataSet);
begin
  if Assigned(FOnDisableControls) then
    FOnDisableControls(Self)
end;

procedure TFIBCustomDataSet.DoOnEnableControls(DataSet: TDataSet);
begin
  if Assigned(FOnEnableControls) then
    FOnEnableControls(Self)
end;

type
  THack = class(TFIBDatabase);

procedure TFIBCustomDataSet.SetActive(Value: Boolean);
begin
  if Value then
    if (csDesigning in ComponentState) and (CmpInLoadedState(Self) or (drsInLoaded in FRunState)) then
      if Assigned(Database) then
        try
          if not Database.Connected then
            begin
              if THack(Database).StreammedConnectFail then
                Exit;
              Database.Open(false);
              if not Database.Connected then
                Exit;
            end;
        except
          Exit;
        end;
  inherited SetActive(Value);

end;

procedure TFIBCustomDataSet.DataEvent(Event: TDataEvent; Info: TFIBDataEventInfo);
begin
  if Event = deFieldChange then
    if Assigned(FOnFieldChange) then
      FOnFieldChange(TField(Info));
  FNeedReloadClientBlobs := Event = deDatasetChange;
  try
    inherited DataEvent(Event, Info);
    if ControlsDisabled then
      begin
        if FControlsEnabled then
          begin
            FControlsEnabled := false;
            DoOnDisableControls(Self);
          end
      end
    else if not FControlsEnabled then
      begin
        FControlsEnabled := True;
        DoOnEnableControls(Self);
      end;
  finally
    FNeedReloadClientBlobs := false;
  end
end;

procedure TFIBCustomDataSet.SetStateFieldValue(State: TDataSetState; Field: TField; const Value: Variant);
begin
  FPriorState := Self.State;
  inherited SetStateFieldValue(State, Field, Value)
end;

function TFIBCustomDataSet.AllocRecordBuffer: TRecordBuffer;
begin
  Result := AllocMem(FRecordBufferSize);
end;

function TFIBCustomDataSet.BlobModified(Field: TField): Boolean;
var
  fs: TStream;
begin
  if not Field.IsBlob then
    begin
      Result := false;
      Exit;
    end;
  if not CachedUpdates then
    Result := TBlobField(Field).Modified
  else
    begin
      fs := CreateBlobStream(Field, bmRead);
      if Assigned(fs) then
        begin
          if Assigned(TFIBDSFieldStream(fs).FFieldStream) then
            Result := TFIBDSFieldStream(fs).FModified or TFIBDSFieldStream(fs).FFieldStream.Modified
          else
            Result := TFIBDSFieldStream(fs).FModified;
          fs.Free;
        end
      else
        Result := false
    end;
end;

function TFIBCustomDataSet.GetRecordFieldInfo(Field: TField; var TableName, FieldName: string; var RecordKeyValues: TFIBVariantArray): Boolean;
var
  PKNames: string;
  KeyPos: Integer;
  PKField: TField;
begin
  TableName := GetRelationTableName(Field);
  FieldName := GetRelationFieldName(Field);
  PKNames := PrimaryKeyFields(TableName, True);
  if PKNames = '' then
    begin
      Result := false;
      Exit;
    end
  else
    begin
      SetLength(RecordKeyValues, 0);
      KeyPos := 1;
      while KeyPos <= Length(PKNames) do
        begin
          PKField := FieldByOrigin(TableName, ExtractFieldName(PKNames, KeyPos));
          if PKField = nil then
            begin
              Result := false;
              Exit;
            end;
          SetLength(RecordKeyValues, Length(RecordKeyValues) + 1);
          RecordKeyValues[Length(RecordKeyValues) - 1] := PKField.Value;
        end;
    end;
  Result := True;
end;

function TFIBCustomDataSet.CreateBlobStream(Field: TField; Mode: TBlobStreamMode): TStream;
var
  pb: PFIBFieldStreamArray;
  StreamIndex: Integer;
  fs, fs1: TFIBFieldStream;
  bs: TFIBBlobStream;
  Buff: TRecordBuffer;

  fOfs: Integer;
  BlobID: TISC_QUAD;
  OriginTableName: string;
  OriginFieldName: string;
  BlobKeyValues: TFIBVariantArray;

  function FillFieldInfo: Boolean;
  begin
    with Database.BlobSwapSupport do
      if not Active or (Length(SwapDirectory) = 0) then
        begin
          Result := false;
          Exit;
        end;
    Result := GetRecordFieldInfo(Field, OriginTableName, OriginFieldName, BlobKeyValues);
  end;

begin
  if not((Field is TFIBBlobField) and TFIBBlobField(Field).IsClientField) then
    if (Mode <> bmRead) and (not Field.ReadOnly) then
      CheckEditState;

  case FTypeDispositionField of
    dfNormal:
      case State of
        dsFilter:
          begin
            Buff := AllocRecordBuffer;
            if FCurrentRecord < FRecordCount then
              ReadRecordCache(FCurrentRecord, Buff, false)
            else
              ReadRecordCache(FRecordCount - 1, Buff, false);
          end;
        else
          Buff := GetActiveBuf;
      end;
    dfRRecNumber:
      begin
        Buff := AllocRecordBuffer;
        if State <> dsOldValue then
          ReadRecordCache(FInspectRecNo, Buff, false)
        else
          ReadRecordCache(FInspectRecNo, Buff, True);
      end;
  end;

  if (Buff = nil) then
    begin
      fs := nil;
      Result := TFIBDSFieldStream.Create(Field, fs, Mode);
      Exit;
    end;

  try
    pb := PFIBFieldStreamArray(Buff + FStreamsBufferOffset);
    StreamIndex := FieldStreamIndex(Field);
    if drsGetBlobStream in FRunState then
      begin
        Result := pb^[StreamIndex];
        Exit;
      end;
    if (pb^[StreamIndex] = nil) or (FNeedReloadClientBlobs and pb^[StreamIndex].IsClientField) then
      begin
        fOfs := FFieldDescrList[Field.FieldNo - 1].fdDataOfs;
        BlobID := PISC_QUAD(@Buff[fOfs])^;
        if (Field is TFIBBlobField) and (TFIBBlobField(Field).FIsClientCalcField) and (Mode = bmRead) then
          begin
            Field.ReadOnly := True;
            bs := TFIBBlobStream.CreateNew(Field.FieldNo, FFieldStreamList);
            fs := bs;
            pb^[StreamIndex] := fs;
            fs.IsClientField := True;
            if Assigned(FOnFillClientBlob) then
              FOnFillClientBlob(Self, TFIBBlobField(Field), bs);
          end
        else
          begin
            if PFIBRecordData(Buff)^.rdFields[Field.FieldNo].fdIsNull then
              begin
                BlobID.gds_quad_high := 0;
                BlobID.gds_quad_low := 0;
              end;
            if ((PFIBRecordData(Buff)^.rdFields[Field.FieldNo].fdIsNull and (Mode = bmRead))) then
              begin
                fs := nil;
              end
            else
              begin
      {$IFDEF SUPPORT_ARRAY_FIELD}
                if Field is TFIBArrayField then
                  fs := TFIBArrayStream.CreateNew(Field.FieldNo, FFieldStreamList, FQSelect[Field.FieldName].ArrayInfo)
                else
      {$ENDIF}
                  begin
                    if FillFieldInfo then
                      bs := TFIBBlobStream.CreateNew(Field.FieldNo, FFieldStreamList,
                        OriginTableName, OriginFieldName, @BlobKeyValues)
                    else
                      bs := TFIBBlobStream.CreateNew(Field.FieldNo, FFieldStreamList);
                    if Field is TFIBBlobField then
                      bs.BlobSubType := TFIBBlobField(Field).FSubType
                    else if Field is TFIBMemoField then
                      bs.BlobSubType := TFIBMemoField(Field).FSubType
                    else
                      bs.BlobSubType := FQSelect[Field.FieldName].AsXSQLVAR^.SqlSubType;
                    fs := bs;
                  end;
                pb^[StreamIndex] := fs;
                fs.Mode := bmReadWrite;
                fs.Database := Database;
                fs.Transaction := Transaction;
                fs.UpdateTransaction := UpdateTransaction;
                fs.BlobID := BlobID;
              end;
          end;

        if (State = dsBrowse) and (fs <> nil) then
          WriteRecordCache(PFIBRecordData(Buff)^.rdRecordNumber, Buff);
      end
    else
      fs := pb^[StreamIndex];
    if Assigned(fs) then
      begin
        fs.UpdateTransaction := UpdateTransaction;

        if (FCacheModelOptions.FBlobCacheLimit > 0) then
          begin
            FOpenedFieldStreams.Remove(fs);
            FOpenedFieldStreams.Add(fs); // Last to Last

            if (FOpenedFieldStreams.Count > FCacheModelOptions.FBlobCacheLimit) then
              begin
                //
                fs1 := TFIBFieldStream(FOpenedFieldStreams[0]);
                // a modified value (CachedUpdates) exists only in the stream until it is stored
                if not fs1.Modified then
                  fs1.DeInitialize;
                FOpenedFieldStreams.Delete(0);
              end;
          end
      end;
    //
    Result := TFIBDSFieldStream.Create(Field, fs, Mode);
  finally
    if (State in [dsFilter]) or (FTypeDispositionField <> dfNormal) then
      FreeRecordBuffer(Buff);
  end;
end;

function TFIBCustomDataSet.CompareBookmarks(Bookmark1, Bookmark2: TBookMark): Integer;
const
  RetCodes: array [Boolean, Boolean] of ShortInt = ((2, -1), (1, 0));
var
  R1, R2: Integer;
begin
  Result := RetCodes[Bookmark1 = nil, Bookmark2 = nil];
  if Result = 2 then // Both bookmarks are initialized
    begin
      R1 := PFIBBookMark(Bookmark1)^.bRecordNumber;
      R2 := PFIBBookMark(Bookmark2)^.bRecordNumber;
      // without a cache (closed dataset) in the order of the numbers, as without a record map
      if FRecordsCache <> nil then
        begin
          R1 := FRecordsCache.RecordByBookMark(R1);
          R2 := FRecordsCache.RecordByBookMark(R2);
        end;
      if R1 < R2 then
        Result := -1
      else if R1 > R2 then
        Result := 1
      else
        Result := 0;
    end;
end;

procedure TFIBCustomDataSet.CacheDelete;
begin
  try
    Include(FRunState, drsInCacheDelete);
    FilterOut(Self);
  finally
    Exclude(FRunState, drsInCacheDelete);
  end
end;

procedure TFIBCustomDataSet.CacheOpen;
begin
  if Active then
    Close;
  FCachedActive := True;
  Open;
end;

procedure TFIBCustomDataSet.RefreshClientFields(ForceCalc: Boolean = True);
var
  B: TBookMark;
  CurEof: Boolean;
begin

  if IsEmpty then
    begin
      First;
      Exit;
    end;

  CurEof := Eof;
  DisableControls;
  DisableScrollEvents;
  if ForceCalc then
    Include(FRunState, drsInRefreshClientFields);
  Inc(FSimpleBookmark);
  B := BookMark;
  try
    BookMark := B;
    if CurEof then
      Next; // Restore Eof Flag only
  finally
    Dec(FSimpleBookmark);
    if ForceCalc then
      Exclude(FRunState, drsInRefreshClientFields);
    EnableScrollEvents;
    EnableControls
  end;
end;

function TFIBCustomDataSet.CanCloneFromDataSet(DataSet: TFIBCustomDataSet): Boolean;
var
  i: Integer;
begin
  Result := FieldCount = DataSet.FieldCount;
  if not Result then
    Exit;
  for i := FieldCount - 1 downto 0 do
    with DataSet.Fields[i] do
      begin
        Result := (Fields[i].DataType = DataType) and (Fields[i].Size = Size) and (Fields[i].FieldKind = FieldKind) and
          not(DataType in [ftBlob, ftBytes]);
        if not Result then
          Exit;
      end;
end;

function TFIBCustomDataSet.CreateCalcFieldAs(Field: TField): TField;
begin
  Result := TFieldClass(Field.ClassType).Create(Owner);
  with Result do
    begin
      Size := Field.Size;
      FieldKind := Field.FieldKind;
      FieldName := Field.FieldName;
      Lookup := Field.Lookup;
      KeyFields := Field.KeyFields;
      LookupDataSet := Field.LookupDataSet;
      LookupResultField := Field.LookupResultField;
      LookupKeyFields := Field.LookupKeyFields;
      DataSet := Self;
    end;
end;

function TFIBCustomDataSet.IsDBKeyField(Field: TObject): Boolean;
var
  FN: Integer;
begin
  if Field is TField then
    FN := TField(Field).FieldNo - 1
  else if Field is TFieldDef then
    FN := TFieldDef(Field).FieldNo - 1
  else
    begin
      Result := false;
      Exit;
    end;
  Result := FQSelect.Prepared and (FQSelect.FieldCount > FN) and (FQSelect.Fields[FN].SqlName = 'DB_KEY')
end;

procedure TFIBCustomDataSet.AssignProperties(Source: TFIBCustomDataSet);
begin
  CheckDatasetClosed('Can''t assign properties');
  CopyProps(Source, Self);
end;

procedure TFIBCustomDataSet.CopyFieldsProperties(Source, Destination: TFIBCustomDataSet);
var
  i: Integer;
  fc: Integer;
  F, f1: TField;
begin
  if (Source = nil) or (Destination = nil) or (Source = Destination) then
    Exit;
  fc := Source.FieldCount - 1;
  for i := 0 to fc do
    begin
      F := Source.Fields[i];
      f1 := Destination.FindField(F.FieldName);
      if f1 = nil then
        Continue;
      with f1 do
        begin
          AutoGenerateValue := F.AutoGenerateValue;
          ConstraintErrorMessage := F.ConstraintErrorMessage;
          CustomConstraint := F.CustomConstraint;
          Tag := F.Tag;
          Index := F.Index;
          EditMask := F.EditMask;
          DisplayWidth := F.DisplayWidth;
          DisplayLabel := F.DisplayLabel;
          Required := F.Required;
          ReadOnly := F.ReadOnly;
          Visible := F.Visible;
          DefaultExpression := F.DefaultExpression;
          Alignment := F.Alignment;

        end;
      if (F is TNumericField) and (f1 is TNumericField) then
        with TNumericField(f1) do
          begin
            DisplayFormat := TNumericField(F).DisplayFormat;
            EditFormat := TNumericField(F).EditFormat;
          end;

      if (F is TIntegerField) and (f1 is TIntegerField) then
        with TIntegerField(f1) do
          begin
            MaxValue := TIntegerField(F).MaxValue;
            MinValue := TIntegerField(F).MinValue;
          end;

      if (F is TDateTimeField) and (f1 is TDateTimeField) then
        TDateTimeField(f1).DisplayFormat := TDateTimeField(F).DisplayFormat;
      if (F is TBooleanField) and (f1 is TBooleanField) then
        TBooleanField(f1).DisplayValues := TBooleanField(F).DisplayValues;
      if (F is TFloatField) and (f1 is TFloatField) then
        with TFloatField(f1) do
          begin
            MaxValue := TFloatField(F).MaxValue;
            MinValue := TFloatField(F).MinValue;
            Precision := TFloatField(F).Precision;
            Currency := TFloatField(F).Currency;
          end;

      if (F is TBCDField) and (f1 is TBCDField) then
        with TBCDField(f1) do
          begin
            MaxValue := TBCDField(F).MaxValue;
            MinValue := TBCDField(F).MinValue;
            Precision := TBCDField(F).Precision;
            Currency := TBCDField(F).Currency;
          end;
    end;
end;

procedure TFIBCustomDataSet.CopyFieldsStructure(Source: TFIBCustomDataSet; RecreateFields: Boolean);
var
  i: Integer;
begin
  if Source = nil then
    Exit;
  CheckInactive;
  if RecreateFields then
    begin
      Source.FieldDefs.Update;
      FieldDefs.Assign(Source.FieldDefs);
      DestroyFields;
      CreateFields;
      if not Source.HasDefaultFields then
        begin
          for i := FieldCount - 1 downto 0 do
            if Source.FindField(Fields[i].FieldName) = nil then
              Fields[i].Free;

          for i := 0 to Source.FieldCount - 1 do
            if (Source.Fields[i].FieldKind in [fkLookup, fkCalculated]) then
              CreateCalcFieldAs(Source.Fields[i]);
        end;
      BindFields(True);
    end
  else
    begin
      FieldDefs.Update;
      BindFields(True);
    end;
  CopyFieldsProperties(Source, Self);
end;

procedure TFIBCustomDataSet.Clone(DataSet: TFIBCustomDataSet; RecreateFields: Boolean; FullCopyProperties: Boolean = false);
begin
  Close;
  Include(FRunState, drsInClone);
  DisableControls;
  try
    if FullCopyProperties then
      begin
        CopyProps(DataSet, Self);
        Close;
      end;
    if DataSet.Active then
      begin
        CopyFieldsStructure(DataSet, RecreateFields);
  {$IFDEF SUPPORT_ARRAY_FIELD}
        PrepareStreamFields;
  {$ENDIF}
        FFieldDescrList.Assign(DataSet.FFieldDescrList);
        FRecordFieldCount := DataSet.FRecordFieldCount;
        FBufferChunkSize := DataSet.FBufferChunkSize;
        FRecordSize := DataSet.FRecordSize;
        FCalcFieldsOffset := DataSet.FCalcFieldsOffset;
        FStreamsBufferOffset := DataSet.FStreamsBufferOffset;
        FRecordBufferSize := DataSet.FRecordBufferSize;
        FRecordCount := DataSet.FRecordCount;
        FStringFieldCount := DataSet.FStringFieldCount;
        FBlockReadSize := DataSet.FBlockReadSize;
        if not Assigned(FRecordsCache) then
          FRecordsCache := TFIBRecordsCache.Create(FCacheModelOptions.FBufferChunks,
            FRecordBufferSize, FBlockReadSize, FStringFieldCount);
        FRecordsCache.Assign(DataSet.FRecordsCache);

        if (Filter <> '') and not Assigned(FFilterParser) then
          ExprParserCreate(FastTrim(Filter), FilterOptions);

        Open;
        if not DataSet.IsEmpty then
          Recno := DataSet.Recno;
        RefreshClientFields(false);
      end;
  finally
    EnableControls;
    Exclude(FRunState, drsInClone);
  end;
end;

procedure TFIBCustomDataSet.OpenAsClone(DataSet: TFIBCustomDataSet);
begin
  if HasDefaultFields then
    Clone(DataSet, True)
  else
    begin
      if not CanCloneFromDataSet(DataSet) then
        begin
          Close;
          raise Exception.Create(Format(SFIBErrorCloneCursor, [CmpFullName(Self), CmpFullName(DataSet)]));
        end;
      Clone(DataSet, false)
    end;
end;

procedure TFIBCustomDataSet.DoSortEx(Fields: TStrings; Ordering: array of Boolean);
var
  FieldRefs: array of TVarRec;
  i: Integer;
begin
  SetLength(FieldRefs, Fields.Count);
  for i := 0 to Fields.Count - 1 do
    FieldRefs[i].VInteger := FBN(Fields[i]).Index;
  DoSort(FieldRefs, Ordering);
end;

procedure TFIBCustomDataSet.DoSortEx(Fields: array of Integer; Ordering: array of Boolean);
var
  FieldRefs: array of TVarRec;
  i: NativeInt;
begin
  SetLength(FieldRefs, High(Fields) + 1);
  for i := 0 to High(Fields) do
    FieldRefs[i].VInteger := Fields[i];
  DoSort(FieldRefs, Ordering);
end;

procedure TFIBCustomDataSet.DoSort(Fields: array of const; Ordering: array of Boolean);
begin
  if State in [dsEdit, dsInsert] then
    Post;
  try
    Include(FRunState, drsInSort);
    Sort(Self, Fields, Ordering);
  finally
    Exclude(FRunState, drsInSort);
    RefreshFilters
  end;
end;

function TFIBCustomDataSet.FieldByRelName(const FName: string): TField;
var
  j: Integer;

begin
  Result := nil;
  if Length(FName) = 0 then
    Exit;
  for j := 0 to Pred(FieldCount) do
    if IsEqualSQLNames(GetRelationFieldName(Fields[j]), FName) then
      begin
        Result := Fields[j];
        Exit
      end;
end;

procedure TFIBCustomDataSet.RestoreMacroDefaultValues;
begin
  FQSelect.RestoreMacroDefaultValues
end;

function TFIBCustomDataSet.PrimaryKeyFields(const TableName: string; RelFieldName: Boolean = false): string;
var
  PrimKeyFields: string;
  i, wc: Integer;
  KeySqlVar: TFIBXSQLVAR;
  tf: TField;
  FN: string;
begin
  Result := '';
  PrimKeyFields := FastTrim(TableInfoCache.GetTableInfo(Database, TableName, false).PrimaryKeyFields[Database]);
  if PrimKeyFields = '' then
    Exit;
  wc := WordCount(PrimKeyFields, [';']);
  if FieldCount > 0 then
    for i := 1 to wc do
      begin
        FN := ExtractWord(i, PrimKeyFields, [';']);
        tf := FieldByOrigin(TableName, FN);
        if tf = nil then
          begin
            Result := '';
            Exit;
          end;
        if RelFieldName then
          Result := Result + iifStr(i > 1, ';', '') + FN
        else
          Result := Result + iifStr(i > 1, ';', '') + tf.FieldName;
      end
  else
    for i := 1 to wc do
      begin
        FN := ExtractWord(i, PrimKeyFields, [';']);
        KeySqlVar := FQSelect.FieldByOrigin(TableName, FN);
        if KeySqlVar = nil then
          begin
            Result := '';
            Exit;
          end;
        if RelFieldName then
          Result := Result + iifStr(i > 1, ';', '') + FN
        else
          Result := Result + iifStr(i > 1, ';', '') + KeySqlVar.Name;
      end;
end;

procedure TFIBCustomDataSet.PrepareAdditionalInfo;
var
  i, oc, fi: Integer;
  tf: TField;
  SQLText: string;
  tmpStr: string;
begin
  if drsInClone in FRunState then
    Exit;

  if (poPersistentSorting in Options) and not VarIsNull(FSortFields) and FIsClientSorting then
    Exit;
  // a local sort without poPersistentSorting ends with the open
  FIsClientSorting := False;
  SQLText := ReadySelectText;
  FSortFields := GetOrderInfo(SQLText, Database.IsFB21OrMore);

  if VarIsNull(FSortFields) then
    Exit;
  oc := VarArrayHighBound(FSortFields, 1);
  for i := 0 to oc do
    begin
      fi := StrToIntDef(FSortFields[i, 0], 0);
      if fi > 0 then
        begin
          tf := FieldByNumber(fi);
          if tf <> nil then
            begin
              FSortFields[i, 0] := tf.FieldName
            end
          else
            FSortFields[i, 0] := 'NotPresented'
        end
      else
        begin
          tmpStr := FSortFields[i, 0];

          fi := PosCh('.', tmpStr);
          if fi <> 0 then
            begin
              tf := FieldByOrigin(tmpStr);
              if tf = nil then
                tf := FieldByOrigin(FullFieldName(SQLText, tmpStr));
            end
          else
            begin
              tf := FindField(tmpStr);
              if tf = nil then
                tf := FieldByRelName(tmpStr);
            end;
          if tf = nil then
            begin
              if FCacheModelOptions.FCacheModelKind = cmkLimitedBufferSize then
                FIBError(feOrderFieldNotInSelect,
                  [CmpFullName(Self), tmpStr]);
              FSortFields := Null;
              Exit
            end
          else
            begin
              FSortFields[i, 0] := tf.FieldName;
            end;
        end;
    end;
end;

procedure TFIBCustomDataSet.DoBeforeOpen; // override;
var
  i: Integer;
begin
  StartTransaction;
  FFilteredCacheInfo.NonVisibleRecords.Clear;
  if DisableCOCount > 0 then
    Exit;
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deBeforeOpen);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deBeforeOpen);
  inherited DoBeforeOpen;

  if FBeforeOpenEvents.Count > 0 then
    for i := 0 to Pred(FBeforeOpenEvents.Count) do
      FBeforeOpenEvents.Event[i](Self)

end;

procedure TFIBCustomDataSet.DoBeforeClose; // override;
var
  i: Integer;
begin
  if HasDefaultFields and Assigned(FFilterParser) then
    FFilterParser.ResetFields;

  if DisableCOCount > 0 then
    Exit;
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deBeforeClose);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deBeforeClose);
  if HasDefaultFields then
    begin
      FFNFields.Clear;
      if Assigned(FFilterParser) then
        FFilterParser.ResetFields;
    end;
  inherited DoBeforeClose;
  for i := 0 to Pred(FBeforeCloseEvents.Count) do
    begin
      FBeforeCloseEvents.Event[i](Self)
    end;
end;

procedure TFIBCustomDataSet.DoAfterClose; // override;
begin
  SetLength(FParamsForFields, 0);
  if DisableCOCount > 0 then
    Exit;
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deAfterClose);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deAfterClose);
  inherited DoAfterClose;
  if poFreeHandlesAfterClose in Options then
    UnPrepare;
  FSQLTextChanges := QSelect.SQLTextChangeCount;
  FHaveRollbackedChanges := False;
end;

procedure TFIBCustomDataSet.DoAfterOpen;

var
  i, L: Integer;
  arr1: array of TVarRec;
  arr2: array of Boolean;

begin
  FDefaultsInited := False;
  SetLength(FParamsForFields, FieldCount);
  FillChar(FParamsForFields[0], SizeOf(TFIBXSQLVAR) * FieldCount, 0);
  if not(csDesigning in ComponentState) then
    if (FSelectSQLTextChanged or FAutoUpdateOptions.Modified) and FAutoUpdateOptions.AutoReWriteSqls then
    begin
      if not FAutoUpdateOptions.UpdateOnlyModifiedFieldsInEffect then
        GenerateSQLs
      else
        with FAutoUpdateOptions do
          if Length(UpdateTableName) > 0 then
          begin
            if IsBlank(KeyFields) then
              KeyFields := PrimaryKeyFields
                (FAutoUpdateOptions.ModifiedTableName);
            if IsBlank(KeyFields) then
              KeyFields := AllKeyFields(FAutoUpdateOptions.ModifiedTableName);

            RefreshSQL.Text := GenerateSQLText(UpdateTableName, KeyFields, skRefresh);
            DeleteSQL.Text := GenerateSQLText(UpdateTableName, KeyFields, FIBDataSet.skDelete);
          end;
      FAutoUpdateOptions.Modified := False
    end;

  FCountUpdatesPending := 0;

  //
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deAfterOpen);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deAfterOpen);

  if not(csDesigning in ComponentState) then
    if (AutoUpdateOptions.AutoParamsToFields) and (FSQLTextChanges < QSelect.SQLTextChangeCount) then
    begin
      FSQLTextChanges := QSelect.SQLTextChangeCount;
      ParseParamToFieldsLinks(AutoUpdateOptions.ParamsToFieldsLinks);
    end;
  if not(csDesigning in ComponentState) and (FFieldOriginRule <> forNoRule) and
    not(drsInLoadFromStream in FRunState) then
    for i := 0 to Pred(FieldCount) do
      Fields[i].Origin := GetFieldOrigin(Fields[i]);

  FRelationTables.Clear;
  if not(csDesigning in ComponentState) and not(drsInLoadFromStream in FRunState) then
    for i := 0 to Pred(FieldCount) do
      if Fields[i].FieldKind = fkData then
        FRelationTables.Add(GetRelationTableName(Fields[i]));

  if FIsClientSorting and FSelectSQLTextChanged then
    begin
      if not(poPersistentSorting in Options) or not SortInfoIsValid then
        begin
          FSortFields := Null;
          FIsClientSorting := false;
        end;
    end;
  inherited;
  if poFetchAll in Options then
    FetchAll;
  if Filtered and Assigned(FFilterParser) and (FFilterParser.ExpressionText <> Filter) then
    Filter := Filter;
  FSelectSQLTextChanged := false;
  if Assigned(FTimerForDetail) then
    FTimerForDetail.Enabled := false;
  if (poPersistentSorting in Options) then
    begin
      if not FIsClientSorting then
        Exit;
      L := SortFieldsCount;
      SetLength(arr1, L);
      SetLength(arr2, L);
      Dec(L);
      for i := 0 to L do
        begin
          arr1[i].VInteger := FindField(FSortFields[i, 0]).Index;
          arr2[i] := FSortFields[i, 1]
        end;
      DoSort(arr1, arr2);
      First;
    end
  else
    begin
      FIsClientSorting := False;
      if not (psGetOrderInfo in PrepareOptions) then
        FSortFields := Null;
    end;

  if FAfterOpenEvents.Count > 0 then
    for i := 0 to Pred(FAfterOpenEvents.Count) do
      FAfterOpenEvents.Event[i](Self)
end;

procedure TFIBCustomDataSet.DoBeforeCancel;
begin
  inherited;
  if not Active then
    FIBError(feDataSetClosed, ['continue after BeforeCancel', CmpFullName(Self)]);
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deBeforeCancel);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deBeforeCancel);
end;

procedure TFIBCustomDataSet.DoAfterCancel;
begin
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deAfterCancel);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deAfterCancel);
  inherited;
end;

procedure TFIBCustomDataSet.DoBeforeDelete;
begin
  if not CanDelete then
    Abort;
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deBeforeDelete);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deBeforeDelete);
  ForceEndWaitMaster;
  if not CanDelete then
    Abort;
  if not CachedUpdates then
    SaveOldBuffer(GetActiveBuf)
  else if TFIBCachedUpdateStatus(PFIBRecordData(GetActiveBuf)^.rdFlags and 7) = cusUnmodified then
    SaveOldBuffer(GetActiveBuf);
  inherited;
  if not Active then
    FIBError(feDataSetClosed, ['continue after BeforeDelete', CmpFullName(Self)])
end;

procedure TFIBCustomDataSet.ForceEndWaitMaster;
begin
  if (DataSource = nil) or (DataSource.DataSet = nil) then
    Exit;
  if WaitEndMasterScroll then
    begin
      if (DataSource.DataSet is TFIBCustomDataSet) then
        TFIBCustomDataSet(DataSource.DataSet).ForceEndWaitMaster;
      if MasterFieldsChanged then
        DoCloseOpen(nil);
      if Assigned(FTimerForDetail) then
        FTimerForDetail.Enabled := false;
    end
end;

procedure TFIBCustomDataSet.DoBeforeEdit;
var
  oldUM: Boolean;
  Buff: PFIBRecordData;
begin
  if not CanEdit then
    Abort;
  if (poProtectedEdit in Options) then
    with AutoUpdateOptions do
      if UpdateStatus = usUnModified then
      begin
        LockRecord(True);
        if EmptyStrings(RefreshSQL) and (AutoReWriteSqls or UpdateOnlyModifiedFieldsInEffect) then
        begin
          QRefresh.SQL.Text := GenerateSQLText(UpdateTableName, KeyFields, skRefresh);
        end;
        InternalRefresh;
        if EmptyStrings(UpdateSQL) and (AutoReWriteSqls or UpdateOnlyModifiedFieldsInEffect) then
        begin
          oldUM := UpdateOnlyModifiedFieldsInEffect;
          if oldUM then
            UpdateOnlyModifiedFields := False;
          try
            QUpdate.SQL.Text := GenerateSQLText(UpdateTableName, KeyFields, skModify);
          finally
            if oldUM then
              UpdateOnlyModifiedFields := True;
          end;
        end;
      end;
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deBeforeEdit);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deBeforeEdit);
  ForceEndWaitMaster;
  if not CanEdit then
    Abort;
  Buff := PFIBRecordData(GetActiveBuf);
  if not CachedUpdates or (TFIBCachedUpdateStatus(Buff^.rdFlags and 7) = cusUnmodified) then
    SaveOldBuffer(TRecordBuffer(Buff));
  inherited;
  if not Active then
    FIBError(feDataSetClosed, ['continue after BeforeEdit', CmpFullName(Self)]);
end;

procedure TFIBCustomDataSet.DoBeforePost; // override;
begin
  if (State = dsInsert) and (FAutoUpdateOptions.WhenGetGenID = wgBeforePost) then
    IncGenerator;
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deBeforePost);

  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deBeforePost);
  if State in [dsEdit, dsInsert] then
    inherited DoBeforePost;
  if not Active then
    FIBError(feDataSetClosed, ['continue after BeforePost', CmpFullName(Self)]);
  if not CachedUpdates then
    AutoGenerateSQLText(State);
end;

procedure TFIBCustomDataSet.DoBeforeInsert;
begin
  ForceEndWaitMaster;
  if not CanInsert then
    Abort;
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deBeforeInsert);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deBeforeInsert);
  if Assigned(BeforeInsert) then
    BeforeInsert(Self);
end;

procedure TFIBCustomDataSet.DoAfterScroll;
begin
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deAfterScroll);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deAfterScroll);
  if FDisableScrollCount = 0 then
    begin
      inherited;
      if Assigned(FScrollTimer) then
        with FScrollTimer do
          begin
            Enabled := false;
            Enabled := True;
          end;
    end;
end;

procedure TFIBCustomDataSet.DoBeforeScroll;
begin
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deBeforeScroll);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deBeforeScroll);
  if FDisableScrollCount = 0 then
    inherited;
end;

procedure TFIBCustomDataSet.DoOnEndScroll(Sender: TObject);
begin
  if Assigned(FScrollTimer) then
    FScrollTimer.Enabled := false;
  if Assigned(FOnEndScroll) then
    FOnEndScroll(Self);
end;

procedure TFIBCustomDataSet.DisableScrollEvents;
begin
  Inc(FDisableScrollCount)
end;

procedure TFIBCustomDataSet.EnableScrollEvents;
begin
  if FDisableScrollCount > 0 then
    Dec(FDisableScrollCount)
end;

procedure TFIBCustomDataSet.DisableCloseOpenEvents;
begin
  Inc(FDisableCOCount)
end;

procedure TFIBCustomDataSet.EnableCloseOpenEvents;
begin
  if FDisableCOCount > 0 then
    Dec(FDisableCOCount)
end;

procedure TFIBCustomDataSet.DisableCalcFields;
begin
  Inc(FDisableCalcFieldsCount)
end;

procedure TFIBCustomDataSet.EnableCalcFields;
begin
  if FDisableCalcFieldsCount > 0 then
    begin
      Dec(FDisableCalcFieldsCount);
      if FDisableCalcFieldsCount = 0 then
        RefreshClientFields(false);
    end;
end;

procedure TFIBCustomDataSet.DoOnPostError(DataSet: TDataSet; E: EDatabaseError; var Action: TDataAction);
begin
  if UseGlobalContainer then
    GlobalContainer.DataSetError(DataSet, deOnPostError, E, Action);
  if FContainer <> nil then
    FContainer.DataSetError(DataSet, deOnPostError, E, Action);
  if Assigned(FUserOnPostError) then
    FUserOnPostError(DataSet, E, Action);
end;

procedure TFIBCustomDataSet.DoAfterDelete; // override;
begin
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deAfterDelete);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deAfterDelete);
  if AutoCommit and CachedUpdates then
  begin
    ApplyUpdatesToDatabase;
    CommitUpdatesToCache
  end;
  inherited;
  if (dcForceMasterRefresh in FDetailConditions) and not CachedUpdates then
    RefreshMasterDS;
end;

procedure TFIBCustomDataSet.DoAfterPost;
var
  ActBuff: TRecordBuffer;
begin
  // The record is posted: AfterPost may edit and post again
  Exclude(FRunState, drsInPost);
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deAfterPost);

  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deAfterPost);
  if (poProtectedEdit in Options) and not CachedUpdates and not(AutoCommit) then
  begin
    ActBuff := GetActiveBuf;
    if PFIBRecordData(ActBuff) <> nil then
    begin
      with PFIBRecordData(ActBuff)^ do
        rdFlags := Byte(cusModified);
      WriteRecordCache(PFIBRecordData(ActBuff)^.rdRecordNumber, ActBuff);
    end
  end;

  if drsInMoveRecord in FRunState then
    try
      MoveRecordToOrderPos;
    finally
      Exclude(FRunState, drsInMoveRecord);
    end;
  inherited;

  if AutoCommit and CachedUpdates then
  begin
    ApplyUpdatesToDatabase;
    CommitUpdatesToCache
  end;
  if (dcForceMasterRefresh in FDetailConditions) and not CachedUpdates then
    RefreshMasterDS;
end;

procedure TFIBCustomDataSet.MoveRecord(OldRecno, NewRecno: Integer; NeedResync: Boolean = True);
begin
  if NewRecno < 1 then
    NewRecno := 1;
  if NewRecno > FRecordCount then
    begin
      FetchAll;
      if NewRecno > FRecordCount then
        NewRecno := FRecordCount;
    end;
  FRecordsCache.MoveRecord(OldRecno - 1, NewRecno - 1);
  if NeedResync then
    Resync([]);
end;

function TFIBCustomDataSet.SetRecordPosInBuffer(NewPos: Integer): Integer;
var
  Distance: Integer;
  MoveDistance: Integer;
begin
  Distance := NewPos - ActiveRecord;
  Result := ActiveRecord;
  if Distance = 0 then
    Exit
  else if Distance > 0 then
    MoveDistance := -Distance - ActiveRecord
  else
    MoveDistance := BufferCount - NewPos - 1;
  DisableScrollEvents;
  DisableControls;
  try
    MoveDistance := MoveBy(MoveDistance);
    MoveBy(-MoveDistance);
    Result := ActiveRecord
  finally
    EnableScrollEvents;
    EnableControls;
  end;
end;

function TFIBCustomDataSet.NeedMoveRecordToOrderPos: Boolean;
var
  i: Integer;
  OrderFieldsCount: Integer;
  FN: string;
  CalculateFieldsForced: Boolean;
begin
  if not Sorted then
    Result := false
  else if not(poKeepSorting in FOptions) and (FCacheModelOptions.CacheModelKind <> cmkLimitedBufferSize) then
    Result := false
  else
    begin
      OrderFieldsCount := VarArrayHighBound(FSortFields, 1) + 1;
      FN := FSortFields[0, 0];
      if OrderFieldsCount = 1 then
        with FBN(FN) do
          begin
            if FieldKind in [fkCalculated, fkLookup] then
              begin
                GetCalcFields(ActiveBuffer);
              end;
            if CachedUpdates then
              Result := True
            else
              Result := Value <> OldValue // CachedUpdates???
          end
      else
        begin
          Result := false;
          CalculateFieldsForced := false;
          for i := 0 to OrderFieldsCount - 1 do
            begin
              FN := FSortFields[i, 0];
              with FBN(FN) do
                begin
                  if (FieldKind in [fkCalculated, fkLookup]) and not CalculateFieldsForced then
                    begin
                      GetCalcFields(ActiveBuffer);
                      CalculateFieldsForced := True;
                    end;
                  Result := Value <> OldValue;
                end;
              if Result then
                Exit;
            end;
        end;
    end;
end;

function TFIBCustomDataSet.AllFieldValues: Variant;
var
  i: Integer;
begin
  Result := VarArrayCreate([0, Fields.Count - 1], varVariant);
  for i := 0 to Fields.Count - 1 do
    Result[i] := Fields[i].Value;
end;

procedure TFIBCustomDataSet.ExportDataToScript(OutPut: TStrings; TableName: string = ''; AllFields: Boolean = false);
var
  FieldList: string;
  i: Integer;
  OriginTableName: string;
begin
  if TableName = '' then
    TableName := AutoUpdateOptions.UpdateTableName;
  if (Length(TableName) > 0) and (TableName[1] = '"') then
    OriginTableName := Copy(TableName, 2, Length(TableName) - 2)
  else
    OriginTableName := TableName;
  FieldList := '';
  if not AllFields then
    for i := 0 to Pred(FieldCount) do
      begin
        if GetRelationTableName(Fields[i]) = OriginTableName then
          FieldList := FieldList + Fields[i].FieldName + ';';
      end;
  GetExportDataScript(Self, TableName, OutPut, True, FieldList)
end;

procedure TFIBCustomDataSet.ExportDataToScriptFile(const FileName: string; TableName: string = ''; AllFields: Boolean = false);
var
  FieldList: string;
  i: Integer;
  OriginTableName: string;
begin
  if TableName = '' then
    TableName := AutoUpdateOptions.UpdateTableName;
  if (Length(TableName) > 0) and (TableName[1] = '"') then
    OriginTableName := Copy(TableName, 2, Length(TableName) - 2)
  else
    OriginTableName := TableName;
  FieldList := '';
  if not AllFields then
    for i := 0 to Pred(FieldCount) do
      begin
        if GetRelationTableName(Fields[i]) = OriginTableName then
          FieldList := FieldList + Fields[i].FieldName + ';';
      end;
  GetExportDataScriptToFile(Self, TableName, FileName, True, FieldList)
end;

procedure TFIBCustomDataSet.MoveRecordToOrderPos;
var
  i, NewPlace: Integer;
  KeyValues: Variant;
  OldVisibleRecno: Boolean;
  OldFiltered: Boolean;
  OrderFieldsCount: Integer;
  ForcedCalculateFields: Boolean;
  OldFValues: Variant;
  oldLockResync: Integer;
  B: TBookMark;
begin
  if IsEmpty then
    Exit;
  OldVisibleRecno := poVisibleRecno in Options;
  OldFiltered := Filtered;
  B := BookMark;
  if Sorted then
    if not(poKeepSorting in Options) then
      FSortFields := Null
    else
      try
        Include(FRunState, drsInMoveRecord);
        DisableControls;
        DisableScrollEvents;
        Options := Options - [poVisibleRecno];
        FIgnoreLocateRecNo := Recno;
        if OldFiltered then
          begin
            Filtered := false;
            First;
            Recno := FIgnoreLocateRecNo
          end;
        OrderFieldsCount := VarArrayHighBound(FSortFields, 1) + 1;
        if OrderFieldsCount = 1 then
          begin
            with FBN(FSortFields[0, 0]) do
              begin
                if FieldKind in [fkCalculated, fkLookup] then
                  GetCalcFields(ActiveBuffer);
                KeyValues := Value
              end;
          end
        else
          begin
            KeyValues := VarArrayCreate([0, OrderFieldsCount - 1], varVariant);
            ForcedCalculateFields := false;
            for i := 0 to OrderFieldsCount - 1 do
              with FBN(FSortFields[i, 0]) do
                begin
                  if (FieldKind in [fkCalculated, fkLookup]) and not ForcedCalculateFields then
                    begin
                      GetCalcFields(ActiveBuffer);
                      ForcedCalculateFields := True
                    end;
                  KeyValues[i] := Value;
                end;
          end;
        OldFValues := AllFieldValues;
        ExtLocate(SortedFields, KeyValues, [eloInSortedDS, eloNearest]);
        // ^^^^^^^^^^^^ Search place for record

        if (Recno > FIgnoreLocateRecNo) and (not Eof) then
          NewPlace := Recno - 1
        else
          NewPlace := Recno;

        if NewPlace <> FIgnoreLocateRecNo then
          begin
            MoveRecord(FIgnoreLocateRecNo, NewPlace, false);
            if FFilteredCacheInfo.NonVisibleRecords.Count > 0 then
              begin
                with FFilteredCacheInfo.NonVisibleRecords do
                  if FIgnoreLocateRecNo > NewPlace then
                    IncValuesInRange(NewPlace, MaxInt, 1)
                  else
                    IncValuesInRange(FIgnoreLocateRecNo, NewPlace, -1)
              end;
          end
        else
          begin
            Recno := FIgnoreLocateRecNo;
          end;
      finally
        Exclude(FRunState, drsInMoveRecord);
        FIgnoreLocateRecNo := -1;
        if OldFiltered then
          begin
            oldLockResync := FLockResync;
            Filtered := OldFiltered;
            FLockResync := oldLockResync;
          end;
        if OldVisibleRecno then
          Options := Options + [poVisibleRecno];

        BookMark := B;
        EnableScrollEvents;
        EnableControls;
      end;
end;

procedure TFIBCustomDataSet.FetchAll;
var
  CurBookmark: TBookMark;
  iCurScreenState: Integer;
begin
  ChangeScreenCursor(iCurScreenState);
  try
    if FQSelect.Eof or not FQSelect.Open then
      Exit;
    DisableControls;
    DisableScrollEvents;
    Inc(FSimpleBookmark);
    try
      CurBookmark := BookMark;
      Last;
      BookMark := CurBookmark;
    finally
      Dec(FSimpleBookmark);
      EnableControls;
      EnableScrollEvents;
    end;
  finally
    RestoreScreenCursor(iCurScreenState);
  end;
end;

(*
  * Free up the record buffer allocated by TDataset
*)
procedure TFIBCustomDataSet.FreeRecordBuffer(var Buffer: TRecordBuffer);
begin
  FreeMem(Buffer);
  Buffer := nil;
end;

procedure TFIBCustomDataSet.PrepareQuery(KindQuery: TFIBSQLKind);
var
  Qry: TFIBQuery;
  OldUpdateTransaction: TFIBTransaction;
  ForceStartTransaction: Boolean;
begin
  case KindQuery of
    skModify: Qry := QUpdate;
    skInsert: Qry := QInsert;
    skDelete: Qry := QDelete;
    else
      Qry := QRefresh;
  end;
  try
    if not EmptyStrings(Qry.SQL) and (not Qry.Prepared) and (Qry.SQL[0] <> SNoAction) then
      begin
        if not Assigned(Qry.Transaction) then
          FIBError(feTransactionNotAssigned, [CmpFullName(Qry)]);
        if not Assigned(Transaction) then
          FIBError(feTransactionNotAssigned, [CmpFullName(Self)]);

        if Qry.Transaction.MainDatabase = Database then
          begin
            OldUpdateTransaction := Qry.Transaction;
            try
              Qry.Transaction := Transaction;
              StartTransaction;
              Qry.Prepare;
            finally
              Qry.Transaction := OldUpdateTransaction
            end;
          end
        else
          begin
            ForceStartTransaction := not Qry.Transaction.InTransaction;
            if ForceStartTransaction then
              Qry.Transaction.StartTransaction;
            Qry.Prepare;
            if ForceStartTransaction then
              Qry.Transaction.Commit;
          end;
      end;
  except
    on E: Exception do
      if (E is EFIBInterbaseError) and (EFIBInterbaseError(E).sqlcode = sqlcode_notpermission) and
        FIBHideGrantError and not(csDesigning in ComponentState) then
        begin
          if KindQuery <> skRefresh then
            FAllowedUpdateKinds := FAllowedUpdateKinds - [TUpdateKind(KindQuery)];
          Abort;
        end
      else
        raise;
  end;
end;

procedure TFIBCustomDataSet.PrepareBookMarkSize;
var
  i, oc: Integer;
  tf: TField;
  Pos: Integer;

  // TIME/TIMESTAMP WITH TIME ZONE keys keep the cache value with its time zone
  function KeySize(tf: TField; DefSize: Integer): Integer;
  var
    fi: PFIBFieldDescr;
  begin
    fi := TimeZoneFieldDescr(Self, tf);
    if fi <> nil then
      Result := fi^.fdDataSize
    else
      Result := DefSize;
  end;

begin
  if not Assigned(FKeyFieldsForBookMark) then
    FKeyFieldsForBookMark := TStringList.Create
  else
    FKeyFieldsForBookMark.Clear;

  BookmarkSize := 2 * SizeOf(Integer);
  if Length(FAutoUpdateOptions.KeyFields) = 0 then
    begin
      case CacheModelOptions.CacheModelKind of
        cmkStandard: BookmarkSize := SizeOf(TFIBBookmark);
        cmkLimitedBufferSize:
          begin
            if VarIsNull(FSortFields) then
              FIBError(feOrderByNotParsed, [CmpFullName(Self) + '.PrepareBookMarkSize']);
            oc := VarArrayHighBound(FSortFields, 1);
            for i := 0 to oc do
              begin
                tf := FN(FSortFields[i, 0]);
                if Assigned(tf) then
                  begin
                    FKeyFieldsForBookMark.AddObject(tf.FieldName, TObject(BookmarkSize));
                    if tf is TFIBStringField then
                      BookmarkSize := BookmarkSize + SizeOf(Boolean) + tf.DataSize - 1
                    else
                      BookmarkSize := BookmarkSize + SizeOf(Boolean) + KeySize(tf, tf.DataSize);
                  end;
              end;
          end;
      end; // case
    end
  else if CacheModelOptions.CacheModelKind = cmkLimitedBufferSize then
    begin
      Pos := 1;
      while Pos <= Length(FAutoUpdateOptions.KeyFields) do
        begin
          tf := FN(ExtractFieldName(FAutoUpdateOptions.KeyFields, Pos));
          if Assigned(tf) then
            begin
              FKeyFieldsForBookMark.AddObject(tf.FieldName, TObject(BookmarkSize));
              BookmarkSize := BookmarkSize + SizeOf(Boolean) + KeySize(tf, tf.DataSize)
            end;
        end;
    end;
end;

{$IFDEF C24}
procedure TFIBCustomDataSet.GetBookmarkData(Buffer: TRecordBuffer; Data: TBookMark);
begin
  GetBookmarkData(TRecordBuffer(Buffer), Pointer(Data));
end;
{$ENDIF}

procedure TFIBCustomDataSet.GetBookmarkData(Buffer: TRecordBuffer; Data: Pointer);
var
  i, L: Integer;
  fi: PFIBFieldDescr;
  tf: TField;
  PIsNull: PAnsiChar;
  FieldSize: Integer;
begin
  if not IsEmpty then
    begin
      FillChar(Data^, BookmarkSize, 0);
      with PFIBBookMark(Data)^ do
        begin
          bRecordNumber := FRecordsCache.BookMarkByRecord
            (PFIBRecordData(Buffer)^.rdRecordNumber);
          bActiveRecord := ActiveRecord;
        end;
      if FSimpleBookmark = 0 then
        begin
          for i := 0 to Pred(FKeyFieldsForBookMark.Count) do
            begin
              tf := FN(FKeyFieldsForBookMark[i]);
              if Assigned(tf) then
                begin
                  if (tf is TFIBStringField) then
                    FieldSize := tf.DataSize - 1
                  else
                    FieldSize := tf.DataSize;

                  PIsNull := PAnsiChar(Data) + Integer(FKeyFieldsForBookMark.Objects[i]);
                  if PFIBRecordData(Buffer)^.rdFields[tf.FieldNo].fdIsNull then
                    PBoolean(PIsNull)^ := True
                  else
                    begin
                      PBoolean(PIsNull)^ := false;
                      fi := FFieldDescrList[tf.FieldNo - 1];
                      if (tf.DataType in [ftWideString, ftString]) then
                        begin
                          if fi^.fdIsSeparateString then
                            begin
                              L := PInteger(PAnsiChar(Buffer + fi^.fdDataOfs))^;
                              if L < FieldSize then
                                FieldSize := L;
                              if poTrimCharFields in Options then
                                while PAnsiChar(Buffer + fi^.fdDataOfs + SizeOf(Integer))
                                  [FieldSize - 1] = ' ' do
                                  Dec(FieldSize);
                              Move(PAnsiChar(Buffer + fi^.fdDataOfs + SizeOf(Integer))^,
                                PAnsiChar(PIsNull + SizeOf(Boolean))^, FieldSize);
                            end
                          else
                            begin
                              L := Length(PAnsiChar(Buffer + fi^.fdDataOfs));
                              if L < FieldSize then
                                FieldSize := L;
                              if poTrimCharFields in Options then
                                while PAnsiChar(Buffer + fi^.fdDataOfs)
                                  [FieldSize - 1] = ' ' do
                                  Dec(FieldSize);
                              Move(PAnsiChar(Buffer + fi^.fdDataOfs)^,
                                PAnsiChar(PIsNull + SizeOf(Boolean))^, FieldSize);
                            end
                        end
                      else
                        case fi^.fdDataType of
                          // Firebird 4 types are stored in the format of the field buffer
                          SQL_INT128, SQL_DEC16, SQL_DEC34:
                            if not CacheToBcd(fi, Buffer + fi^.fdDataOfs, PBcd(PIsNull + SizeOf(Boolean))^) then
                              PBoolean(PIsNull)^ := True;
                          // the value with its time zone, see PrepareBookMarkSize
                          SQL_TIME_TZ_EX, SQL_TIMESTAMP_TZ_EX:
                            Move(PAnsiChar(Buffer + fi^.fdDataOfs)^,
                              PAnsiChar(PIsNull + SizeOf(Boolean))^, fi^.fdDataSize);
                          else
                            Move(PAnsiChar(Buffer + fi^.fdDataOfs)^, PAnsiChar(PIsNull + SizeOf(Boolean))^, FieldSize);
                        end;
                    end;
                end;
            end;
        end;
    end;
end;

function TFIBCustomDataSet.GetBookmarkFlag(Buffer: TRecordBuffer): TBookmarkFlag;
begin
  if (State = dsBrowse) and not IsEmpty then
    Result := bfCurrent
  else
    Result := PFIBRecordData(Buffer)^.rdBookmarkFlag;
end;

function TFIBCustomDataSet.GetCanModify: Boolean;
begin
  Result := CanEdit or CanInsert or CanDelete
end;

function TFIBCustomDataSet.GetCurrentRecord(Buffer: TRecordBuffer): Boolean;
begin
  if not IsEmpty and (GetBookmarkFlag(ActiveBuffer) = bfCurrent) then
    begin
      UpdateCursorPos;
      ReadRecordCache(PFIBRecordData(ActiveBuffer)^.rdRecordNumber, Buffer, false);
      Result := True;
    end
  else
    Result := false;
end;

function TFIBCustomDataSet.GetDataSource: TDataSource;
begin
  if FSourceLink = nil then
    Result := nil
  else
    Result := FSourceLink.DataSource;
end;

function TFIBCustomDataSet.GetFieldClass(FieldType: TFieldType): TFieldClass;
begin
  Result := nil;
  if (FieldType <= ftTypedBinary) then
    Result := DefaultFieldClasses[FieldType]
  else
    case FieldType of
      ftGuid: Result := TFIBGuidField;
      ftWideString: Result := TFIBWideStringField;
      ftLargeint: Result := TFIBLargeIntField;
      ftFMTBcd: Result := TFIBFMTBCDField;
{$IFDEF SUPPORT_ARRAY_FIELD}
      ftBytes: Result := TFIBArrayField;
{$ENDIF}
      ftWideMemo: Result := TFIBMemoField;
    end;
end;

function TFIBCustomDataSet.RecordFieldValue(Field: TField; RecNumber: Integer): Variant;
var
  p, P1: Pointer;
  fi: PFIBFieldDescr;
  NeedRecalcField: Boolean;
  tmpCurrency: Currency;
  tmpDateTime: TDateTime;
  BcdValue: TBcd;

  // TDateTime of a calculated date/time field value (TDateTimeRec)
  function NativeToDateTime(Data: Pointer): TDateTime;
{$IFDEF C24}
  var
    Native, Value: TValueBuffer;
  begin
    SetLength(Native, SizeOf(TDateTimeRec));
    Move(Data^, Native[0], SizeOf(TDateTimeRec));
    SetLength(Value, SizeOf(TDateTime));
    DataConvert(Field, Native, Value, False);
    Move(Value[0], Result, SizeOf(TDateTime));
  end;
{$ELSE}
  begin
    DataConvert(Field, Data, @Result, False);
  end;
{$ENDIF}

begin
  CheckActive;
  case FCacheModelOptions.FCacheModelKind of
    cmkStandard:
      begin
        if FRecordCount < RecNumber then
          FetchNext(RecNumber - FRecordCount + 1);
        if FRecordCount < RecNumber then
          raise Exception.Create(CmpFullName(Self) + '.' + 'Can''t read record ' + IntToStr(RecNumber));
        if UniDirectional then
          RecNumber := RecNumber mod FCacheModelOptions.FBufferChunks
      end;
    cmkLimitedBufferSize:
      begin
        if (RecNumber - 1 <= FPartition.EndPartRecordNo) and (RecNumber - 1 >= FPartition.BeginPartRecordNo) then
          RecNumber := RecNumber mod FCacheModelOptions.FBufferChunks
        else
          raise Exception.Create(CmpFullName(Self) + '.' + 'Can''t read record ' + IntToStr(RecNumber));
      end;
  end;
  NeedRecalcField := Field.FieldKind in [fkCalculated, fkLookup];
  if NeedRecalcField then
    NeedRecalcField := not FCalcFieldsSavedCache or
      not GetBit(PFIBSavedRecordData(FRecordsCache.PRecBuffer(RecNumber))^.rdFlags, 7);
  if NeedRecalcField or Field.IsBlob then
    begin
      FInspectRecNo := RecNumber - 1;
      try
        FTypeDispositionField := dfRRecNumber;
        Result := Field.Value;
      finally
        FTypeDispositionField := dfNormal
      end;
    end
  else
    begin
      if Field.FieldNo > 0 then
        begin
          fi := FFieldDescrList[Field.FieldNo - 1];
          p := FRecordsCache.GetFieldData(RecNumber, fi^.fdDataOfs - DiffSizesRecData, fi^.fdStrIndex, P1);
          if PFIBSavedRecordData(P1).rdFields[Field.FieldNo].fdIsNull then
            begin
              Result := Null;
              Exit;
            end;

          if p = nil then
            Result := Null
          else
            case fi^.fdDataType of
              SQL_VARYING, SQL_TEXT:
                begin
                  if fi^.fdIsSeparateString then
                    begin
                      case Field.DataType of
                        ftString: Result := DecodeString(PFIBByteString(p)^, StringFieldCodePage(Field));
                        ftWideString: Result := WideString(DecodeString(PFIBByteString(p)^, StringFieldCodePage(Field)));
                      end;

                      if poTrimCharFields in FOptions then
                        Result := VarTrimRight(Result);
                    end
                  else
                    case Field.DataType of
                      ftString:
                        begin
                          Result := DecodeString(FastCopy(AnsiString(PAnsiChar(p)), 1, fi^.fdDataSize),
                            StringFieldCodePage(Field));
                          if poTrimCharFields in FOptions then
                            Result := VarTrimRight(Result);
                        end;
                      ftWideString:
                        begin
                          // fdDataSize: bytes, Size: characters
                          Result := WideString(DecodeString(FastCopy(AnsiString(PAnsiChar(p)), 1, fi^.fdDataSize),
                            StringFieldCodePage(Field)));
                          if poTrimCharFields in FOptions then
                            Result := VarTrimRight(Result);
                        end;
                      ftGuid: Result := GUIDAsString(PGuid(p)^);

                    end;
                end;

              SQL_DOUBLE: Result := PDouble(p)^;
              SQL_FLOAT: Result := PSingle(p)^;
              SQL_LONG:
                if fi^.fdDataScale <> 0 then
                  Result := PLong(p)^ / E10[-fi^.fdDataScale]
                else
                  Result := PLong(p)^;
              SQL_SHORT:
                if fi^.fdDataScale <> 0 then
                  Result := PShort(p)^ / E10[-fi^.fdDataScale]
                else
                  Result := PShort(p)^;
              SQL_TIMESTAMP: Result := TimeStampToDateTime(MSecsToTimeStamp(PDateTime(p)^));
              SQL_BLOB: ;

              SQL_TYPE_DATE:
                begin
                  Result := TimeStampToDateTime(TimeStamp(PInteger(p)^, 0));
                end;
              SQL_TYPE_TIME: Result := TimeStampToDateTime(TimeStamp(DateDelta, PInteger(p)^));
              SQL_INT64:
                case Field.DataType of
                  ftFloat: Result := PDouble(p)^;
                  ftBCD:
                    begin
                      if fi^.fdDataScale = 0 then
                        Result := PInt64(p)^
                      else
                        begin
                          Int64ToBCD(PInt64(p)^, -fi^.fdDataScale, BcdValue);
                          VarFMTBcdCreate(Result, BcdValue);

                          ;
                          if Field.Size = 4 then
                            Result := VarAsType(Result, varCurrency);
                        end;

                    end;
                  ftLargeint: Result := PInt64(p)^;
                end;
              SQL_INT128, SQL_DEC16, SQL_DEC34:
                if CacheToBcd(fi, p, BcdValue) then
                  VarFMTBcdCreate(Result, BcdValue)
                else
                  Result := FBRawToDouble(fi^.fdDataType, fi^.fdDataScale, p);
              SQL_TIME_TZ_EX, SQL_TIMESTAMP_TZ_EX: Result := TimeZoneCacheToDateTime(fi, p);
              IB_SQL_BOOLEAN, SQL_BOOLEAN: Result := PBoolean(p)^;
            end;
        end
      else
        begin
          // Calc
          p := FRecordsCache.GetFieldData(RecNumber, FBlockReadSize + Field.Offset, -1, P1);
          if p = nil then
            Result := Null
          else
            begin
              if not PBoolean(p)^ then
                begin
                  Result := Null;
                  Exit;
                end;
              Inc(PAnsiChar(p), SizeOf(Boolean));
              case Field.DataType of
                ftString: Result := FastCopy(AnsiString(PAnsiChar(p)), 1, Field.Size);
                ftSmallint: Result := PSmallint(p)^;
                ftInteger: Result := PInteger(p)^;
                ftBoolean: Result := PBoolean(p)^;
                ftCurrency: Result := PCurrency(p)^;
                ftBCD:
                  begin
                    if BCDToCurr(TBcd(p^), tmpCurrency) then
                      Result := tmpCurrency
                    else
                      Result := Null;
                  end;
                ftDate, ftTime, ftDateTime:
                  begin
                    tmpDateTime := NativeToDateTime(p);
                    if tmpDateTime = 0 then
                      Result := Null
                    else
                      Result := tmpDateTime;
                  end;
                ftFloat: Result := PDouble(p)^;
                ftWideString:
                  if Database.NeedUnicodeFieldsTranslation then
      {$IFDEF C22}
                    Result := WideString(PWideChar(p))
      {$ELSE}
                    Result := UTF8ToString(PAnsiChar(p))
      {$ENDIF}
                  else
                    Result := AnsiString(PAnsiChar(p));
                ftGuid: Result := GUIDAsString(PGuid(p)^);
                ftLargeint: Result := PInt64(p)^;
              end;
            end;
        end;
    end;
end;

function TFIBCustomDataSet.RecordFieldValue(Field: TField; aBookmark: TBookMark): Variant;
begin
  if BookmarkValid(aBookmark) then
    Result := RecordFieldValue(Field, FRecordsCache.RecordByBookMark(PFIBBookMark(aBookmark)^.bRecordNumber) + 1)
  else
    Result := Null
end;

function TFIBCustomDataSet.StringFieldCharSetID(Field: TField): Integer;
var
  fi: PFIBFieldDescr;
begin
  fi := DataFieldDescr(Self, Field);
  if fi <> nil then
    Result := Byte(fi^.fdSubType)
  else
    Result := -1;
end;

function TFIBCustomDataSet.StringFieldCodePage(Field: TField): Word;
var
  CharSetID: Integer;
begin
  CharSetID := StringFieldCharSetID(Field);
  if (CharSetID >= 0) and Assigned(Database) then
    Result := Database.Capabilities.TextCodePage(CharSetID)
  else
    Result := FIBCodePageSystem;
end;

function TFIBCustomDataSet.BlobFieldCharSetID(Field: TField): Integer;
var
  fi: PFIBFieldDescr;
begin
  fi := DataFieldDescr(Self, Field);
  // text BLOB: the charset is in sqlscale
  if (fi <> nil) and (fi^.fdSubType = 1) then
    Result := Byte(fi^.fdDataScale)
  else
    Result := -1;
end;

function TFIBCustomDataSet.BlobFieldCodePage(Field: TField): Word;
var
  CharSetID: Integer;
begin
  CharSetID := BlobFieldCharSetID(Field);
  if (CharSetID >= 0) and Assigned(Database) then
    Result := Database.Capabilities.BlobCodePage(CharSetID)
  else
    Result := FIBCodePageSystem;
end;

function TFIBCustomDataSet.FieldSQLType(Field: TField): Integer;
var
  fi: PFIBFieldDescr;
begin
  fi := DataFieldDescr(Self, Field);
  if fi <> nil then
    Result := fi^.fdDataType
  else
    Result := 0;
end;

function TFIBCustomDataSet.TimeZoneFieldZone(Field: TField; Old: Boolean; out ZoneID: Word;
  out ExtOffset: SmallInt): Boolean;
var
  fi: PFIBFieldDescr;
  Buff: TRecordBuffer;
  Allocated: Boolean;
  Data: Pointer;
begin
  Result := False;
  ZoneID := 0;
  ExtOffset := FBUnresolvedOffset;
  fi := TimeZoneFieldDescr(Self, Field);
  if fi = nil then
    Exit;
  Allocated := (FTypeDispositionField = dfRRecNumber) or Old;
  if FTypeDispositionField = dfRRecNumber then
    begin
      Buff := AllocRecordBuffer;
      ReadRecordCache(FInspectRecNo, Buff, Old);
    end
  else if Old then
    Buff := GetOldBuffer
  else
    Buff := GetActiveBuf;
  if Buff = nil then
    Exit;
  try
    if PFIBRecordData(Buff)^.rdFields[Field.FieldNo].fdIsNull then
      Exit;
    Data := Buff + fi^.fdDataOfs;
    if fi^.fdDataType = SQL_TIME_TZ_EX then
      begin
        ZoneID := PISC_TIME_TZ_EX(Data)^.time_zone;
        ExtOffset := PISC_TIME_TZ_EX(Data)^.ext_offset;
      end
    else
      begin
        ZoneID := PISC_TIMESTAMP_TZ_EX(Data)^.time_zone;
        ExtOffset := PISC_TIMESTAMP_TZ_EX(Data)^.ext_offset;
      end;
    Result := True;
  finally
    if Allocated then
      FreeRecordBuffer(Buff);
  end;
end;

function TFIBCustomDataSet.TimeZoneFieldLiteralZone(Field: TField; Old: Boolean): string;
var
  ZoneID: Word;
  ExtOffset: SmallInt;
begin
  Result := '';
  if not TimeZoneFieldZone(Field, Old, ZoneID, ExtOffset) or (ZoneID = FBSessionZoneID) then
    Exit;
  Result := FBTimeZoneName(ZoneID);
  if Result = '' then
    // a region unknown to the built-in table: its offset keeps the moment of a fetched value
    if ExtOffset <> FBUnresolvedOffset then
      Result := FBFormatZoneOffset(ExtOffset)
    else
      FIBError(feInvalidDataConversion, [nil]);
end;

// XE3+: the RTL converts through the TValueBuffer overload; the Pointer overload is only reached
// by the deprecated TField.GetData/SetData(Pointer)
{$IFDEF C24}
procedure TFIBCustomDataSet.DataConvert(Field: TField; Source: TValueBuffer; {$IFDEF C25}var {$ENDIF}Dest: TValueBuffer; ToNative: Boolean);
begin
  if not ConvertFieldData(Field, Pointer(Source), Pointer(Dest), ToNative) then
    inherited;
end;
{$ELSE}
procedure TFIBCustomDataSet.DataConvert(Field: TField; Source, Dest: Pointer; ToNative: Boolean);
begin
  if not ConvertFieldData(Field, Source, Dest, ToNative) then
    inherited;
end;
{$ENDIF}

// Converts what TDataSet would convert otherwise; False leaves the conversion to TDataSet. Time and
// BCD as the Pointer overload of TDataSet, used before XE3: the TValueBuffer one keeps the sign of
// a time (negative before 1899-12-30, the server rejects it) and the BCD scale of 4
function TFIBCustomDataSet.ConvertFieldData(Field: TField; Source, Dest: Pointer; ToNative: Boolean): Boolean;
var
  ws: WideString;
  s: AnsiString;
  L: Integer;
  fi: PFIBFieldDescr;
begin
  case Field.DataType of
    ftTime:
      begin
        Result := ToNative;
        if ToNative then
          PInteger(Dest)^ := DateTimeToTimeStamp(PDateTime(Source)^).Time;
        Exit;
      end;
    ftBCD:
      begin
        Result := True;
        if ToNative then
          CurrToBCD(PCurrency(Source)^, PBcd(Dest)^, 32, Field.Size)
        else if not BCDToCurr(PBcd(Source)^, PCurrency(Dest)^) then
          raise EOverflow.CreateFmt(SFieldOutOfRange, [Field.DisplayName]);
        Exit;
      end;
  end;
  // wide string data fields: the code page of the column
  Result := (Field is TWideStringField) and (Field.FieldKind = fkData);
  if not Result then
    Exit;
  if StringFieldCodePage(Field) = FIBCodePageUTF8 then
    begin
      Result := ToNative;
      if ToNative then
        begin
          FillChar(Dest^, Field.DataSize, 0);
          s := UTF8Encode(PWideChar(Source));
          L := Length(s);
          fi := DataFieldDescr(Self, Field);
          // cut, it could end within a character
          if (fi <> nil) and (L > fi^.fdDataSize) then
            FIBError(feParamValueTooLong, [CmpPropPath(Self, Field.FieldName), L, fi^.fdDataSize]);
          if L > 0 then
            Move(s[1], Dest^, (L + 1) * SizeOf(AnsiChar));
        end
      else
        begin
          // TField.GetData fills buffers of Size units, as TDataSet.DataConvert; a longer value breaks
          // the data packet of a DataSnap provider. AsString and Value do not come here
          L := Field.Size;
          if (L > 0) and (Integer(StrLen(PWideChar(Source))) > L) and
            (PWideChar(Source)[L] >= #$DC00) and (PWideChar(Source)[L] <= #$DFFF) then
            Dec(L);
          StrLCopy(PWideChar(Dest), PWideChar(Source), L);
          Result := True;
        end;
    end
  else
    begin
      // the system code page: wide string fields of other charsets are Unicode (UTF-8)
      FillChar(Dest^, Field.DataSize, 0);
      if ToNative then
        begin
          s := AnsiString(PWideChar(Source));
          L := Length(s);
          if L > 0 then
            Move(s[1], Dest^, L);
        end
      else
        begin
          ws := WideString(AnsiString(PAnsiChar(Source)));
          L := Length(ws);
          if L > 0 then
            Move(ws[1], Dest^, (L + 1) * SizeOf(WideChar));
        end;
    end;
end;

function TFIBCustomDataSet.GetBlobFieldData(FieldNo: Integer; var Buffer: TBlobByteData): Integer; // MIDAS
var
  Stream: TStream;
  blField: TBlobField;
  s: AnsiString;
  ws: string;
begin
  blField := FieldByNumber(FieldNo) as TBlobField;
  Stream := CreateBlobStream(blField, bmRead);
  // a FIBPlus blob stream holds at most MaxInt bytes
  Result := Integer(Stream.Size);
  if Result = 0 then
    Stream.Free
  else if blField.DataType = ftWideMemo then
    try
      blField.Transliterate := false;
      SetLength(s, Result);
      Stream.Read(s[1], Result);
      ws := UTF8ToString(s);
      if Length(Buffer) <= Length(ws) * SizeOf(WideChar) then
        SetLength(Buffer, Length(ws) * SizeOf(WideChar) + 3);
      Move(ws[1], Buffer[0], Length(ws) * SizeOf(WideChar));
      Result := Length(ws) * SizeOf(WideChar)
    finally
      Stream.Free;
    end
  else
    try
      if Length(Buffer) <= Result then
        SetLength(Buffer, Result + Result div 4);
      Stream.Read(Buffer[0], Result);
    finally
      Stream.Free;
    end;
end;

{$IFDEF C24}
function TFIBCustomDataSet.GetFieldData(Field: TField; {$IFDEF C25}var {$ENDIF}Buffer: TValueBuffer): Boolean;
begin
  Result := GetFieldData(Field, Pointer(Buffer))
end;
{$ENDIF}

function TFIBCustomDataSet.GetFieldData(Field: TField; Buffer: Pointer): Boolean;
var
  Buff, Data: TRecordBuffer;
  CurrentRecord: PFIBRecordData;
  fi: PFIBFieldDescr;
  L: Integer;
  Allocated: Boolean;

  function IsValidRecord: Boolean;
  begin
    case FCacheModelOptions.CacheModelKind of
      cmkLimitedBufferSize:
        begin
          Result := (CurrentRecord^.rdRecordNumber >= FPartition^.BeginPartRecordNo) and
            (CurrentRecord^.rdRecordNumber <= FPartition^.EndPartRecordNo) or (State = dsInsert)
        end;
      else
        Result := (State <> dsBrowse) or (CurrentRecord^.rdRecordNumber < FRecordCount)
    end;
  end;

  procedure GetInspectRecBuffer;
  var
    dsState: TDataSetState;
    OldDisableCalcFields: Integer;
  begin
    dsState := State;
    Allocated := (dsState <> dsCalcFields) and (Field.FieldKind in [fkLookup, fkCalculated]);
    if Allocated and FCalcFieldsSavedCache then
      begin
        Allocated := (drsInRefreshClientFields in FRunState) or
          not GetBit(PFIBSavedRecordData(FRecordsCache.PRecBuffer(FInspectRecNo + 1))^.rdFlags, 7)
      end;
    if Allocated then
      begin
        Buff := AllocRecordBuffer;
        ReadRecordCache(FInspectRecNo, Buff, State = dsOldValue);
        if (Field.FieldKind in [fkLookup, fkCalculated]) then
          begin
            OldDisableCalcFields := FDisableCalcFieldsCount;
            FDisableCalcFieldsCount := 0;
            try
              try
                SetTempState(dsCalcFields);
                GetRecordCalcFields(Buff);
              finally
                FDisableCalcFieldsCount := OldDisableCalcFields;
                RestoreState(dsState);
              end
            except
              // an exception of OnCalcFields
              FreeRecordBuffer(Buff);
              Allocated := false;
              raise;
            end;
          end;
      end
    else
      begin
        Allocated := (dsState in [dsOldValue, dsFilter]) or
          ((FTypeDispositionField = dfRRecNumber) and (dsState <> dsCalcFields));
        if Allocated then
          begin
            Buff := AllocRecordBuffer;
            ReadRecordCache(FInspectRecNo, Buff, State = dsOldValue)
          end
        else
          Buff := GetActiveBuf;
      end;
  end;

begin
  Result := false;
  if (drsInFieldValidate in FRunState) and not(State = dsOldValue) then
    if (Field = FValidatedField) and (FValidatedRec = ActiveRecord) then
      begin
        Result := FValidatingFieldBuffer <> nil;
        if Result and (Buffer <> nil) then
          // TField.CopyData moves GetIOSize bytes, for string fields at least
          // dsMaxStringSize, while field buffers have DataSize bytes
          if Field is TFIBWideStringField then
            TFIBWideStringField(Field).CopyData(FValidatingFieldBuffer, Buffer)
          else
            Move(FValidatingFieldBuffer^, Buffer^, Field.DataSize);
        Exit;
      end;

  Allocated := false;
  case FTypeDispositionField of
    dfNormal:
      begin
        if (FCurrentRecord < 0) and (drsInCacheDelete in FRunState) then
          Exit;
        FInspectRecNo := FCurrentRecord;
        if (drsInFilterProc in FRunState) or (drsInGetRecordProc in FRunState) then
          begin
            case FCacheModelOptions.FCacheModelKind of
              cmkStandard:
                if (FInspectRecNo < 0) or (FInspectRecNo >= FRecordCount) then
                  Exit;
              cmkLimitedBufferSize:
                if (FInspectRecNo < FPartition^.BeginPartRecordNo) or (FInspectRecNo > FPartition^.EndPartRecordNo) then
                  Exit;
            end;
            GetInspectRecBuffer;
          end
        else
          case State of
            dsNewValue: Buff := GetNewBuffer;
            dsOldValue:
              begin
                Buff := GetOldBuffer;
                if Field.FieldKind in [fkCalculated, fkLookup] then
                  try
                    GetRecordCalcFields(Buff);
                  except
                    FreeRecordBuffer(Buff);
                    raise;
                  end;
                Allocated := True;
              end;
            else
              Buff := GetActiveBuf;
          end
      end;
    dfRRecNumber:
      begin
        if (FInspectRecNo < 0) or (FInspectRecNo >= FRecordCount) then
          Exit;
        GetInspectRecBuffer
      end;
  end;

  try
    if (Buff = nil) then
      Exit;

    if (State <> dsOldValue) and (not IsVisibleStat(Buff)) then
      Exit;

    CurrentRecord := PFIBRecordData(Buff);

    if (Field.FieldNo > 0) and (Field.FieldNo <= FRecordFieldCount) and IsValidRecord then
      begin
        Result := not CurrentRecord^.rdFields[Field.FieldNo].fdIsNull;
        if (Buffer = nil) then
          Exit;
        if Result then
          begin
            fi := FFieldDescrList[Field.FieldNo - 1];
            Data := Buff + fi^.fdDataOfs;
            case fi^.fdDataType of
              SQL_VARYING, SQL_TEXT:
                begin
                  // LengthExp
                  if fi^.fdIsSeparateString then
                    begin
                      L := PInteger(Data)^;
                      Inc(Data, SizeOf(Integer));
                      if not(drsInFieldAsData in FRunState) then
                        if (poTrimCharFields in FOptions) then
                          begin
                            while (L > 0) and (PAnsiChar(Data)[L - 1] = ' ') do
                              Dec(L);
                          end;
                    end
                  else if (Field.DataType = ftGuid) or fi^.fdIsDBKey then
                    L := fi^.fdDataSize - 1
                  else if drsInFieldAsData in FRunState then
                    begin
                      // the length is not stored: all bytes but the zeros that fill the rest
                      L := fi^.fdDataSize;
                      while (L > 0) and (PAnsiChar(Data)[L - 1] = #0) do
                        Dec(L);
                    end
                  else if TFIBDataBuffer(Data)[0] <> ZeroData then
                    begin
                      L := 0;
                      while (L < fi^.fdDataSize) and (PAnsiChar(Data)[L] <> #0) do
                        Inc(L);
                      if (poTrimCharFields in FOptions) then
                        begin
                          while (L > 0) and (PAnsiChar(Data)[L - 1] = ' ') do
                            Dec(L);
                        end;
                    end
                  else
                    L := 0;
                  if Field is TFIBStringField then
                    TFIBStringField(Field).FValueLength := L
                  else if Field is TFIBWideStringField then
                    TFIBWideStringField(Field).FValueLength := L;
                  if L = 0 then
                    begin
                      case Field.DataType of
                        ftWideString: PWideChar(Buffer)[0] := #0
                        else
                          TFIBDataBuffer(Buffer)[0] := ZeroData;
                      end
                    end
                  else
                    begin
                      case Field.DataType of
                        ftString:
                          begin
                            Move(Data^, Buffer^, L);
                            TFIBStringField(Field).FValueLength := L;
                            TFIBDataBuffer(Buffer)[L] := ZeroData
                          end;
                        ftWideString:
                          begin
                            if (StringFieldCodePage(Field) = FIBCodePageUTF8) and not(drsInFieldAsData in FRunState) then
                              begin
                                // writes the terminator; the capacity is in UTF-16 units
                                if Utf8ToUnicode(PWideChar(Buffer), Cardinal(Field.DataSize div SizeOf(WideChar)),
                                  PAnsiChar(Data), Cardinal(L)) = 0 then
                                  FIBError(feInvalidDataConversion, [nil]);
                              end
                            else
                              begin
                                Move(Data^, Buffer^, L);
                                TFIBDataBuffer(Buffer)[L] := ZeroData;
                              end;
                          end;
                        ftGuid:
                          begin
                            GUIDAsStringToPChar(PGuid(Data), Buffer);
                            TFIBDataBuffer(Buffer)[38] := ZeroData
                          end
                      end;
                    end;
                end;
              SQL_FLOAT: PDouble(Buffer)^ := PSingle(Data)^;
              SQL_LONG:
                if fi^.fdDataScale <> 0 then
                  PDouble(Buffer)^ := PLong(Data)^ / E10[-fi^.fdDataScale]
                else
                  PLong(Buffer)^ := PLong(Data)^;
              SQL_SHORT:
                if fi^.fdDataScale <> 0 then
                  PDouble(Buffer)^ := PShort(Data)^ / E10[-fi^.fdDataScale]
                else
                  PShort(Buffer)^ := PShort(Data)^;
              SQL_TIMESTAMP: PDouble(Buffer)^ := PDouble(Data)^;
              SQL_TYPE_TIME, SQL_TYPE_DATE: PLong(Buffer)^ := PLong(Data)^;
              SQL_INT128, SQL_DEC16, SQL_DEC34:
                if not CacheToBcd(fi, Data, TBcd(Buffer^)) then
                  if Field = FRawDecimalField then
                    begin
                      Move(Data^, FRawDecimalData, fi^.fdDataSize);
                      FRawDecimalReturned := True;
                      Result := false;
                    end
                  else
                    FIBError(feInvalidDataConversion, [nil]);
              SQL_TIME_TZ_EX: PInteger(Buffer)^ := FBTimeTZToMSecs(PISC_TIME_TZ_EX(Data)^);
              SQL_TIMESTAMP_TZ_EX:
                PDouble(Buffer)^ := FBTimeStampTZToMSecs
                  (PISC_TIMESTAMP_TZ_EX(Data)^);
              else
                begin
                  // Avoid BCD Overflow
                  if (Field.DataType = ftBCD) and (not(Field is TFIBBCDField) or not TFIBBCDField(Field).FDataAsComp)
                    then
                    begin
                      // from TDataPacketWriter
                      Result := Int64ToBCD(PInt64(Data)^, -fi^.fdDataScale, TBcd(Buffer^))
                    end
                  else
                    Move(Data^, Buffer^, fi^.fdDataSize);
                end;
            end;
          end
      end
    else if (Field.FieldNo < 0) then
      begin
        // Calculated Fields
        Result := Boolean(Buff[FCalcFieldsOffset + Field.Offset]);
        if (Buffer = nil) then
          Exit;
        if Result then
          begin
            Move(Buff[FCalcFieldsOffset + Field.Offset + SizeOf(Boolean)], Buffer^, Field.DataSize);
          end;
      end;

  finally
    if Allocated then
      FreeRecordBuffer(Buff);
  end;
end;

function TFIBCustomDataSet.GetStateFieldValue(State: TDataSetState; Field: TField): Variant;
var
  SaveState: TDataSetState;
begin
  if (Self.State = dsInsert) and (State = dsOldValue) then
    Result := Null
  else
    begin
      case Field.FieldKind of
        fkData, fkInternalCalc: Result := inherited GetStateFieldValue(State, Field);
        // fkData, fkInternalCalc,
        fkCalculated, fkLookup:
          case State of
            dsNewValue, dsCurValue: Result := Field.Value;
            dsOldValue:
              begin
                SaveState := Self.State;
                try
                  SetTempState(State);
                  Result := Field.AsVariant
                finally
                  RestoreState(SaveState);
                end;
              end;
            else
              Result := Null
          end;
      end;
    end;
end;

(*
  * GetRecNo and SetRecNo both operate off of 1-based indexes as
  * opposed to 0-based indexes.
  * This is because we want LastRecordNumber/RecordCount = 1
*)
function TFIBCustomDataSet.GetRealRecNo: Integer;
var
  ActBuff: TRecordBuffer;
begin
  ActBuff := GetActiveBuf;
  if ActBuff = nil then
    Result := 0
  else
    Result := PFIBRecordData(ActBuff)^.rdRecordNumber + 1;
end;

function TFIBCustomDataSet.GetCacheRecNo: Integer;
begin
  if State = dsFilter then
    Result := FCurrentRecord
  else
    Result := GetRealRecNo;
end;

function TFIBCustomDataSet.GetRecNo: Integer;
begin
  if poVisibleRecno in Options then
    Result := VisibleRecno
  else
    Result := GetCacheRecNo
end;

procedure TFIBCustomDataSet.ClearCalcFields(Buffer: TRecordBuffer);
begin
  // For Set LookUp null value
  if (FDisableCalcFieldsCount = 0) and (CalcFieldsSize > 0) then
    begin
      if State in [dsEdit, dsInsert] then
        begin
          FillChar(Buffer[FCalcFieldsOffset], FRecordBufferSize - FCalcFieldsOffset, 0);
        end
    end;
end;

// XE4+: the RTL calls the TRecBuf overload, TDataSet forwards it to the deprecated TRecordBuffer one
{$IFDEF C25}
procedure TFIBCustomDataSet.GetCalcFields(Buffer: TRecBuf);
{$ELSE}
procedure TFIBCustomDataSet.GetCalcFields(Buffer: TRecordBuffer);
{$ENDIF}
var
  RecordData: PFIBRecordData;
begin
  if (FDisableCalcFieldsCount = 0) and (CalcFieldsSize > 0) then
    begin
      RecordData := PFIBRecordData(Buffer);
      if not FCalcFieldsSavedCache then
        inherited GetCalcFields(Buffer)
      else if not GetBit(RecordData^.rdFlags, 7) or (drsInRefreshClientFields in FRunState) then
        begin
          inherited GetCalcFields(Buffer);
          RecordData^.rdFlags := SetBit(RecordData^.rdFlags, 7, True);
          WriteRecordCache(RecordData^.rdRecordNumber, TRecordBuffer(Buffer));
        end
    end;
end;

procedure TFIBCustomDataSet.GetRecordCalcFields(Buffer: TRecordBuffer);
begin
{$IFDEF C25}
  GetCalcFields(TRecBuf(Buffer));
{$ELSE}
  GetCalcFields(Buffer);
{$ENDIF}
end;

procedure TFIBCustomDataSet.ShiftCurRec;
var
  i: Integer;
begin
  Inc(FCurrentRecord, FCacheModelOptions.FBufferChunks);
  Inc(FPartition^.EndPartRecordNo, FCacheModelOptions.FBufferChunks);
  Inc(FPartition^.BeginPartRecordNo, FCacheModelOptions.FBufferChunks);

  for i := 0 to BufferCount - 1 do
    begin
      Inc(PFIBRecordData(Buffers[i]).rdRecordNumber, BufferChunks);
      // VCL Cache
      // Refresh cache of dataset
    end;
end;

function TFIBCustomDataSet.GetRecord(Buffer: TRecordBuffer; GetMode: TGetMode; DoCheck: Boolean): TGetResult;
var
  Action: TDataAction;

  procedure ChangeCurSelect(NewSelect: TFIBQuery);
  begin
    FQCurrentSelect.Close;
    FQCurrentSelect := NewSelect;
    AssignSQLObjectParams(FQCurrentSelect, [Self]);
    FQCurrentSelect.Params.AssignValues(FQSelect.Params);
    if FQCurrentSelect.Open then
      FQCurrentSelect.Close;
    FQCurrentSelect.ExecQuery;
  end;

begin
  Action := daAbort;
  Result := grError;
  Include(FRunState, drsInGetRecordProc);
  try
    case GetMode of
      gmCurrent:
        case FCacheModelOptions.CacheModelKind of
          cmkStandard:
            begin

              if (FCurrentRecord >= 0) then
                begin
                  if FCurrentRecord < FRecordCount then
                    ReadRecordCache(FCurrentRecord, Buffer, false)
                  else
                    begin
                      while (not FQSelect.Eof) and (FCurrentRecord >= FRecordCount) and (FQSelect.Next <> nil) do
                        begin
                          FetchCurrentRecordToBuffer(FQSelect, FRecordCount, Buffer);
                          Inc(FRecordCount);
                        end;
                      Dec(FCurrentRecord);
                      if (FCurrentRecord >= 0) then
                        ReadRecordCache(FCurrentRecord, Buffer, false)
                    end;
                  Result := grOk;
                end
              else
                Result := grBOF;
            end;
          cmkLimitedBufferSize:
            begin
              if (FCurrentRecord >= FPartition^.BeginPartRecordNo) then
                begin
                  if (FCurrentRecord <= FPartition^.EndPartRecordNo) and (FCurrentRecord >= 0) then
                    begin
                      ReadRecordCache(FCurrentRecord, Buffer, false);
                      Result := grOk;
                    end
                  else if FPartition^.IncludeEof then
                    Result := grEOF
                  else
                    Result := grError;
                end
              else if FPartition^.IncludeBof then
                Result := grBOF
              else
                Result := grError;
            end;
        end;
      gmNext:
        begin
          Result := grOk;
          case FCacheModelOptions.CacheModelKind of
            cmkStandard:
              begin
                if (FCurrentRecord < FRecordCount - 1) then
                  begin
                    Inc(FCurrentRecord);
                    ReadRecordCache(FCurrentRecord, Buffer, false)
                  end
                else
                  begin
                    if FCurrentRecord = FRecordCount then
                      Result := grEOF
                    else if FCurrentRecord = FRecordCount - 1 then
                      begin
                        if (FQSelect.Eof) then
                          Result := grEOF
                        else
                          begin
                            if FQSelect.Next <> nil then
                              begin
                                Inc(FCurrentRecord);
                                if (FQSelect.Eof) then
                                  Result := grEOF
                              end
                            else
                              Result := grEOF;
                          end;

                        if (Result <> grEOF) then
                          begin
                            FetchCurrentRecordToBuffer(FQSelect, FCurrentRecord, Buffer);
                            Inc(FRecordCount);
                          end;
                      end
                  end;
              end;
            cmkLimitedBufferSize:
              if (FCurrentRecord + 1 >= FPartition^.BeginPartRecordNo) and
                (FCurrentRecord + 1 <= FPartition^.EndPartRecordNo) then
                begin
                  Inc(FCurrentRecord);
                  ReadRecordCache(FCurrentRecord, Buffer, false)
                end
              else if (FQCurrentSelect = FQSelect) or (FQCurrentSelect = FQSelectPart) then
                begin
                  if (FQCurrentSelect.Eof) then
                    begin
                      FPartition^.IncludeEof := True;
                      Result := grEOF;
                    end
                  else
                    begin
                      FQCurrentSelect.Next;
                      if (FCurrentRecord > -1) or (not FQCurrentSelect.Eof) then
                        Inc(FCurrentRecord);
                      if FQCurrentSelect.Eof then
                        begin
                          FPartition^.IncludeEof := True;
                          Result := grEOF;
                        end
                      else
                        begin
                          FetchCurrentRecordToBuffer(FQCurrentSelect, FCurrentRecord, Buffer);
                          Inc(FPartition^.EndPartRecordNo);
                          if FPartition^.BeginPartRecordNo < 0 then
                            FPartition^.BeginPartRecordNo := FCurrentRecord
                          else if (FPartition^.EndPartRecordNo -
                            FPartition^.BeginPartRecordNo) >= FCacheModelOptions.FBufferChunks then
                            begin
                              Inc(FPartition^.BeginPartRecordNo);
                              FPartition^.IncludeBof := false;
                            end;
                          FRecordCount := FPartition^.EndPartRecordNo - FPartition^.BeginPartRecordNo + 1;
                        end;
                    end;
                end
              else
                begin
                  // change the direction
                  if FPartition^.IncludeEof then
                    Result := grEOF
                  else
                    begin
                      ChangeCurSelect(FQSelectPart);
                      if FQCurrentSelect.Next = nil then
                        begin
                          FPartition^.IncludeEof := True;
                          Result := grEOF
                        end
                      else
                        begin
                          Inc(FCurrentRecord);
                          if (FPartition^.EndPartRecordNo - FPartition^.BeginPartRecordNo) >=
                            FCacheModelOptions.FBufferChunks - 1 then
                            begin
                              FRecordsCache.MoveRecord
                              (FPartition^.BeginPartRecordNo mod FCacheModelOptions. FBufferChunks,
                                FCurrentRecord mod FCacheModelOptions.FBufferChunks);
                              Inc(FPartition^.BeginPartRecordNo);
                              FPartition^.IncludeBof := false;
                            end;
                          Inc(FPartition^.EndPartRecordNo);
                          FetchCurrentRecordToBuffer(FQCurrentSelect, FCurrentRecord, Buffer);
                          Result := grOk;
                        end;
                    end;
                end;
          end;
        end;
      gmPrior:
        begin
          case FCacheModelOptions.CacheModelKind of
            cmkStandard:
              begin
                if (FCurrentRecord > 0) and (FCurrentRecord <= FRecordCount) then
                  begin
                    Dec(FCurrentRecord);
                    ReadRecordCache(FCurrentRecord, Buffer, false);
                    Result := grOk;
                  end
                else if (FCurrentRecord = -1) then
                  Result := grBOF
                else if (FCurrentRecord = 0) then
                  begin
                    Dec(FCurrentRecord);
                    Result := grBOF;
                  end
              end;
            cmkLimitedBufferSize:
              begin
                if (FCurrentRecord - 1 >= FPartition^.BeginPartRecordNo) and
                  (FCurrentRecord - 1 <= FPartition^.EndPartRecordNo) then
                  begin
                    Dec(FCurrentRecord);
                    if (FCurrentRecord = -1) then
                      begin
                        FPartition^.IncludeBof := True;
                        Result := grBOF
                      end
                    else
                      begin
                        ReadRecordCache(FCurrentRecord, Buffer, false);
                        Result := grOk;
                      end
                  end
                else if (FCurrentRecord = -1) then
                  begin
                    FPartition^.IncludeBof := True;
                    Result := grBOF
                  end
                else if (FPartition^.BeginPartRecordNo = FCurrentRecord) then
                  begin
                    if (FQCurrentSelect = FQSelectDesc) or (FQCurrentSelect = FQSelectDescPart) then
                      begin
                        if FQCurrentSelect.Next = nil then
                          begin
                            Dec(FCurrentRecord);
                            FPartition^.IncludeBof := True;
                            Result := grBOF
                          end
                        else
                          begin
                            Dec(FCurrentRecord);
                            if FCurrentRecord = -1 then
                              begin
                                ShiftCurRec;
                              end
                            else
                              begin
                                FRecordsCache.MoveRecord
                                (FPartition^.EndPartRecordNo mod BufferChunks,
                                  FCurrentRecord mod FCacheModelOptions.FBufferChunks);
                                FPartition^.IncludeEof := false;
                              end;

                            Dec(FPartition^.BeginPartRecordNo);
                            with FPartition^ do
                              if EndPartRecordNo - BeginPartRecordNo >= FCacheModelOptions.FBufferChunks then
                                Dec(FPartition^.EndPartRecordNo);

                            FetchCurrentRecordToBuffer(FQCurrentSelect, FCurrentRecord, Buffer);
                            Result := grOk;
                          end;
                      end
                    else
                      begin
                        if FPartition^.IncludeBof then
                          Result := grBOF
                        else
                          begin
                            // U-turn

                            ChangeCurSelect(FQSelectDescPart);
                            if FQCurrentSelect.Next = nil then
                              begin
                                FPartition^.IncludeBof := True;
                                Result := grBOF
                              end
                            else
                              begin
                                Dec(FCurrentRecord);

                                if FCurrentRecord = -1 then
                                  ShiftCurRec;

                                if (FPartition^.EndPartRecordNo -
                                  FPartition^.BeginPartRecordNo) > FCacheModelOptions.FBufferChunks then
                                  begin
                                    FRecordsCache.MoveRecord
                                    (FPartition^.EndPartRecordNo mod FCacheModelOptions. FBufferChunks,
                                      FCurrentRecord mod FCacheModelOptions. FBufferChunks);
                                    FPartition^.IncludeEof := false;
                                  end;
                                Dec(FPartition^.BeginPartRecordNo);
                                with FPartition^ do
                                  if EndPartRecordNo - BeginPartRecordNo >= FCacheModelOptions.FBufferChunks then
                                    Dec(FPartition^.EndPartRecordNo);

                                FetchCurrentRecordToBuffer(FQCurrentSelect, FCurrentRecord, Buffer);
                                Result := grOk;
                              end;
                          end;
                      end;
                  end;
              end;
          end;
        end;
    end;
    if Result = grOk then
      Result := AdjustCurrentRecord(Buffer, GetMode);
    if Result = grOk then
      with PFIBRecordData(Buffer)^ do
        begin
          rdBookmarkFlag := bfCurrent;
          GetRecordCalcFields(Buffer);
        end
    else if (Result = grEOF) and Assigned(Buffer) then
      begin
        PFIBRecordData(Buffer)^.rdBookmarkFlag := bfEOF;
      end
    else if (Result = grBOF) and Assigned(Buffer) then
      begin
        PFIBRecordData(Buffer)^.rdBookmarkFlag := bfBOF;
      end
    else if (Result = grError) and Assigned(Buffer) then
      begin
        PFIBRecordData(Buffer)^.rdBookmarkFlag := bfEOF;
      end;
  except
    On E: EDatabaseError do
      begin
        Exclude(FRunState, drsInGetRecordProc);
        Action := daFail;
        if Assigned(FOnGetRecordError) then
          FOnGetRecordError(Self, E, Action);
        case Action of
          daFail: raise;
          daAbort: Abort;
        end;
      end;
  end;
  Exclude(FRunState, drsInGetRecordProc);
end;

function TFIBCustomDataSet.GetRecordCount: Integer;
begin

  if not UniDirectional then
    Result := FRecordCount - FDeletedRecords
  else if FRecordCount < FCacheModelOptions.FBufferChunks then
    Result := FRecordCount - FDeletedRecords
  else
    Result := FCacheModelOptions.FBufferChunks;

  if Filtered and (poVisibleRecno in Options) then
    Result := VisibleRecordCount
  else if Result < FAllRecordCount - FDeletedRecords then
    Result := FAllRecordCount - FDeletedRecords
end;

function TFIBCustomDataSet.GetRecordSize: Word;
begin
  // the TDataSet property is a Word
  if FRecordBufferSize > High(Word) then
    Result := High(Word)
  else
    Result := Word(FRecordBufferSize);
end;

procedure TFIBCustomDataSet.RefreshMasterDS;
var
  mdVisRecno: Boolean;
begin
  mdVisRecno := false;
  if (DataSource <> nil) and (DataSource.DataSet <> nil) then
    try
      if DataSource.DataSet is TFIBCustomDataSet then
        begin
          mdVisRecno := poVisibleRecno in TFIBCustomDataSet(DataSource.DataSet).Options;
          if mdVisRecno then
            TFIBCustomDataSet(DataSource.DataSet).Options :=
              TFIBCustomDataSet(DataSource.DataSet).Options - [poVisibleRecno]
        end;
      DataSource.DataSet.Refresh;
    finally
      if mdVisRecno then
        TFIBCustomDataSet(DataSource.DataSet).Options :=
          TFIBCustomDataSet(DataSource.DataSet).Options + [poVisibleRecno]
    end;
end;

procedure TFIBCustomDataSet.AutoStartUpdateTransaction;
begin
  if (UpdateTransaction <> nil) then
    if not UpdateTransaction.InTransaction and (poStartTransaction in Options) then
      UpdateTransaction.StartTransaction;
end;

procedure TFIBCustomDataSet.AutoCommitUpdateTransaction;
begin
  if FAutoCommit and (UpdateTransaction <> nil) then
    with UpdateTransaction do
      if UpdateTransaction.InTransaction then
        begin
          if (UpdateTransaction <> Transaction) and (TimeoutAction <> TACommitRetaining) then
            UpdateTransaction.Commit
          else
            CommitRetaining;
        end;
end;

procedure TFIBCustomDataSet.SwapRecords(Recno1, Recno2: Integer);
var
  R1, R2: TRecordBuffer;
begin
  if Recno1 = Recno2 then
    Exit;
  if (Recno1 < 0) or (Recno2 < 0) then
    Exit;
  if (Recno1 > FRecordCount) or (Recno2 > FRecordCount) then
    Exit;
  R1 := AllocRecordBuffer;
  R2 := AllocRecordBuffer;
  try
    ReadRecordCache(Recno1 - 1, R1, false);
    ReadRecordCache(Recno2 - 1, R2, false);
    PFIBRecordData(R1)^.rdRecordNumber := Recno2 - 1;
    PFIBRecordData(R2)^.rdRecordNumber := Recno1 - 1;
    WriteRecordCache(Recno1 - 1, R2);
    WriteRecordCache(Recno2 - 1, R1);
    RefreshClientFields(True);
  finally
    FreeRecordBuffer(R1);
    FreeRecordBuffer(R2);
  end;
end;

// InsertRecord, AppendRecord: the new record is positioned as by Insert, Append.
// AddRecord calls the TRecBuf overload, TDataSet does not forward it to Pointer.
procedure TFIBCustomDataSet.InternalAddRecord(Buffer: {$IFDEF C30}TRecBuf{$ELSE}Pointer{$ENDIF}; Append: Boolean);
begin
  if Append then
    begin
      // also when UniDirectional, as Append + Post does
      InternalLast;
      SetBookmarkFlag(TRecordBuffer(Buffer), bfEOF);
    end
  else if not IsEmpty then
    PFIBRecordData(Buffer)^.rdRecordNumber := FCurrentRecord;
  InternalPost;
end;

procedure TFIBCustomDataSet.InternalCancel;
var
  Buff: TRecordBuffer;
begin
  inherited InternalCancel;
  Buff := GetActiveBuf;
  if Buff <> nil then
    begin
      if (State = dsInsert) then
        begin
          if FRecordCount = 0 then
            FCurrentRecord := -1
          else
            begin
              case GetBookmarkFlag(Buff) of
                bfEOF:
                  case CacheModelOptions.CacheModelKind of
                    cmkStandard: FCurrentRecord := RecordCount - 1;
                    cmkLimitedBufferSize: FCurrentRecord := FPartition^.EndPartRecordNo
                  end;
                else
                  Inc(FCurrentRecord);
              end;
            end;
        end;
    end;
  UpdateFieldStreams(Buff, ufsCancel, false, false);
end;

procedure TFIBCustomDataSet.CloseCursor;
begin
  inherited CloseCursor;
  FQSelect.Close;
  if csDesigning in ComponentState then
    UnPrepare;
end;

procedure TFIBCustomDataSet.InternalClose;
begin
  ClearFieldStreamList;
  FCurrentRecord := -1;
  FOpen := false;
  FRecordCount := 0;
  FDeletedRecords := 0;
  FRecordSize := 0;

  FBPos := 0;
  FOBPos := 0;
  FBEnd := 0;
  FOBEnd := 0;
  FRecordsCache.Free;
  FRecordsCache := nil;
  BindFields(false); // Unbind the fields
  if HasDefaultFields then
    DestroyFields;
  FFieldDescrList.Clear;
  FCachedActive := false;
  // Open sends the master BLOBs again
  FreeAndNil(FMasterBlobs);
end;

procedure TFIBCustomDataSet.InternalDelete;
var
  Buff: TRecordBuffer;
  iCurScreenState: Integer;
begin
  ChangeScreenCursor(iCurScreenState);
  try
    Buff := GetActiveBuf;
    // Cannot delete a record without a FQDelete query existing.
    if CanDelete then
      begin
        if not CachedUpdates then
          begin
            InternalDeleteRecord(FQDelete, Buff);
            if FCacheModelOptions.CacheModelKind = cmkLimitedBufferSize then
              InternalFullRefresh(false);

          end
        else
          begin
            with PFIBRecordData(Buff)^ do
              begin
                if TFIBCachedUpdateStatus(rdFlags and 7) = cusInserted then
                  begin
                    TFIBCachedUpdateStatus(rdFlags) := cusUninserted;
                    Dec(FCountUpdatesPending)
                  end
                else
                  begin
                    if not(drsInCacheRefresh in FRunState) then
                      begin
                        // a deleted record keeps its original values, Undelete returns it unmodified
                        if TFIBCachedUpdateStatus(rdFlags and 7) = cusModified then
                          ReadRecordCache(rdRecordNumber, Buff, True)
                        else
                          Inc(FCountUpdatesPending);
                        TFIBCachedUpdateStatus(rdFlags) := cusDeleted;
                      end;
                  end;
              end;
            WriteRecordCache(PFIBRecordData(Buff)^.rdRecordNumber, Buff);
          end;
        Inc(FDeletedRecords);
      end
    else
      FIBError(feCannotDelete, [CmpFullName(Self)]);
    FFilteredCacheInfo.AllRecords := -1;
  finally
    RestoreScreenCursor(iCurScreenState);
  end;
end;

procedure TFIBCustomDataSet.InternalFirst;
begin
  case FCacheModelOptions.CacheModelKind of
    cmkStandard: FCurrentRecord := -1;
    cmkLimitedBufferSize:
      if (FQCurrentSelect <> FQSelect) or (FPartition^.BeginPartRecordNo > 0) then
        begin
          FQCurrentSelect.Close;
          if FQSelect.Open then
            FQSelect.Close;
          FQSelect.ExecQuery;
          FQCurrentSelect := FQSelect;
          with FPartition^ do
            begin
              BeginPartRecordNo := -1;
              EndPartRecordNo := -1;
              IncludeEof := false;
              IncludeBof := True;
            end;
        end;
  end;
  FCurrentRecord := -1;
end;

type
  PBookMark = ^TBookMark;

function TFIBCustomDataSet.CompareBookMarkAndRecno(BookMark: TBookMark; Rno: Integer; OnlyFields: Boolean = false): Boolean;
var
  TempBuf: TRecordBuffer;
  TempBookMark: PBookMark;
begin
  TempBuf := AllocRecordBuffer;
  GetMem(TempBookMark, BookmarkSize);
  try
    ReadRecordCache(Rno, TempBuf, false);
    GetBookmarkData(TempBuf, TempBookMark);
    PFIBBookMark(TempBookMark)^.bActiveRecord := PFIBBookMark(BookMark)
      ^.bActiveRecord;
    if OnlyFields then
      PFIBBookMark(TempBookMark)^.bRecordNumber := PFIBBookMark(BookMark)
        ^.bRecordNumber;
    Result := CompareMem(TempBookMark, BookMark, BookmarkSize);
  finally
    FreeMem(TempBuf);
    FreeMem(TempBookMark);
  end;
end;

function TFIBCustomDataSet.RefreshAround(BaseQuery: TFIBQuery;
  var BaseRecNum: Integer; IgnoreEmptyBaseQuery: Boolean = True;
  ReopenBaseQuery: Boolean = True): Boolean;

var
  RecShifted: Boolean;

  procedure ExecCurSelect(aCurSelect: TFIBQuery; SourceObject: IFIBParamSource);
  begin
    aCurSelect.Close;
    AssignSQLObjectParams(aCurSelect, [SourceObject]);
    aCurSelect.Params.AssignValues(FQSelect.Params);
    aCurSelect.ExecQuery;
  end;

  function FetchAround(aCurSelect: TFIBQuery; RecordsLimit: Integer; Arrow: SmallInt; FromRecNum: Integer = -1): Boolean;
  var
    i: Integer;
  begin
    if FromRecNum = -1 then
      FCurrentRecord := BaseRecNum
    else
      FCurrentRecord := FromRecNum;
    i := RecordsLimit;
    Result := false;
    while (i > 0) and (aCurSelect.Next <> nil) do
      begin
        Result := True;
        Inc(FCurrentRecord, Arrow);
        if FCurrentRecord = -1 then
          begin
            ShiftCurRec;
            RecShifted := True;
          end;

        FetchRecordToCache(aCurSelect, FCurrentRecord);
        if Arrow < 0 then
          begin
            FPartition^.BeginPartRecordNo := FCurrentRecord;
            if FPartition^.EndPartRecordNo = -1 then
              FPartition^.EndPartRecordNo := FPartition^.BeginPartRecordNo
          end
        else
          begin
            FPartition^.EndPartRecordNo := FCurrentRecord;

            if FPartition^.BeginPartRecordNo = -1 then
              FPartition^.BeginPartRecordNo := FPartition^.EndPartRecordNo;
          end;
        Dec(i);
      end;
    if aCurSelect.Eof then
      if Arrow < 0 then
        FPartition^.IncludeBof := True
      else
        FPartition^.IncludeEof := True;
  end;

var
  RecordSource: IFIBParamSource;
  EmptyDataSet: Boolean;
  NotFetchedCount: Integer;
begin
  with BaseQuery do
    begin
      if ReopenBaseQuery then
        begin
          Close;
          Params.AssignValues(FQSelect.Params);
          ExecQuery;
          Next;
          Result := not Eof;
        end
      else
        Result := RecordCount > 0;

    end;
  EmptyDataSet := True;
  if Result or (not IgnoreEmptyBaseQuery) then
    begin
      if BaseRecNum < (FCacheModelOptions.FBufferChunks div 2) then
        BaseRecNum := FCacheModelOptions.FBufferChunks div 2;

      if Result then
        begin
          EmptyDataSet := false;
          FetchRecordToCache(BaseQuery, BaseRecNum);
          FPartition^.BeginPartRecordNo := BaseRecNum;
          FPartition^.EndPartRecordNo := BaseRecNum;
          RecordSource := BaseQuery
        end
      else
        begin
          RecordSource := Self;
        end;

      FPartition^.IncludeBof := false;
      FPartition^.IncludeEof := false;

      ExecCurSelect(FQSelectDescPart, RecordSource);
      ExecCurSelect(FQSelectPart, RecordSource);
      if not Result then
        begin
          FPartition^.BeginPartRecordNo := -1;
          FPartition^.EndPartRecordNo := -1;
        end;

      RecShifted := false;

      if FetchAround(FQSelectDescPart, FCacheModelOptions.FBufferChunks div 2, -1) then
        EmptyDataSet := false;

      if not Result then
        Dec(BaseRecNum);

      NotFetchedCount :=
        FCacheModelOptions.FBufferChunks - (FPartition^.EndPartRecordNo - FPartition^.BeginPartRecordNo + 1);
      if FetchAround(FQSelectPart, NotFetchedCount, 1) then
        EmptyDataSet := false;

      NotFetchedCount :=
        FCacheModelOptions.FBufferChunks - (FPartition^.EndPartRecordNo - FPartition^.BeginPartRecordNo + 1);
      if NotFetchedCount > 0 then
        FetchAround(FQSelectDescPart, NotFetchedCount, -1, FPartition^.BeginPartRecordNo);

      FQSelectDescPart.Close;
      if RecShifted then
        Inc(BaseRecNum, FCacheModelOptions.FBufferChunks);
      if Result then
        FCurrentRecord := BaseRecNum
      else if EmptyDataSet then
        FCurrentRecord := -1
      else
        FCurrentRecord := BaseRecNum + 1;
      FQCurrentSelect := FQSelectPart;

      BaseQuery.Close;
    end;
end;

procedure TFIBCustomDataSet.InternalGotoBookmark(BookMark: {$IFDEF C30}TBookMark{$ELSE}Pointer{$ENDIF});
var
  Rno: Integer;
  i: Integer;
  tf: TField;
  AddrValue: Pointer;
  fi: PFIBFieldDescr;
  KeyParam: TFIBXSQLVAR;

  procedure StdGotoBookMark;
  begin
    if Rno > -1 then
      begin
        MoveBy(PFIBBookMark(BookMark)^.bActiveRecord - ActiveRecord);
        FCurrentRecord := Rno;
      end;
  end;

  function InWorkArea: Boolean;
  begin
    Result := (Rno > -1) and (Rno >= FPartition^.BeginPartRecordNo) and (Rno <= (FPartition^.EndPartRecordNo));
  end;

  procedure SetScaledParam(Param: TFIBXSQLVAR; Value: Int64; Scale: Integer);
  var
    Bcd: TBcd;
  begin
    if Scale = 0 then
      Param.AsInt64 := Value
    else
    begin
      Int64ToBCD(Value, -Scale, Bcd);
      Param.AsBcd := Bcd;
    end;
  end;

begin
  if State <> dsBrowse then
    raise Exception.Create('Can''t use bookmark. DataSet not in browse mode');
  Include(FRunState, drsInGotoBookMark);
  // Resync enables them again, also for an invalid bookmark
  DisableControls;
  DisableScrollEvents;
  try
    if not BookmarkValid(TBookMark(BookMark)) then
      begin
        Inc(FLockResync);
        Exit;
      end;

    Rno := FRecordsCache.RecordByBookMark(PFIBBookMark(BookMark)^.bRecordNumber);
    case FCacheModelOptions.CacheModelKind of
      cmkStandard:
        StdGotoBookMark;
      cmkLimitedBufferSize:
        begin
          if InWorkArea and CompareBookMarkAndRecno(BookMark, Rno) then
            begin
              StdGotoBookMark;
              Exit;
            end
          else
            begin
              for i := FPartition^.BeginPartRecordNo to FPartition^.
                EndPartRecordNo do
                begin
                  if CompareBookMarkAndRecno(BookMark, i, True) then
                    begin
                      MoveBy(PFIBBookMark(BookMark)^.bActiveRecord - ActiveRecord);
                      FCurrentRecord := FRecordsCache.BookMarkByRecord(i - 1);
                      Exit;
                    end;
                end;
              with FQBookMark do
                begin
                  if Open then
                    Close;

                  for i := 0 to Pred(FKeyFieldsForBookMark.Count) do
                    begin
                      if Boolean(PAnsiChar(BookMark) [Integer(FKeyFieldsForBookMark.Objects[i])]) then
                        ParamByName(LocateParamPrefix + FKeyFieldsForBookMark [i]).Clear
                      else
                        begin
                          tf := Self.FN(FKeyFieldsForBookMark[i]);
                          AddrValue := @PAnsiChar(BookMark)
                            [Integer(FKeyFieldsForBookMark.Objects[i]) + SizeOf(Boolean)];
                          fi := TimeZoneFieldDescr(Self, tf);
                          if fi <> nil then
                            // exact value with its time zone
                            CacheToTimeZoneParam
                            (ParamByName(LocateParamPrefix + FKeyFieldsForBookMark[i]), fi, AddrValue)
                          else if Assigned(tf) then
                            begin
                              KeyParam := ParamByName(LocateParamPrefix + FKeyFieldsForBookMark[i]);
                              fi := FFieldDescrList[tf.FieldNo - 1];
                              // numbers are kept in the server format of the column
                              case fi^.fdDataType of
                                SQL_SHORT: SetScaledParam(KeyParam, PSmallint(AddrValue)^, fi^.fdDataScale);
                                SQL_LONG: SetScaledParam(KeyParam, PInteger(AddrValue)^, fi^.fdDataScale);
                                SQL_INT64:
                                  if tf.DataType = ftFloat then
                                    KeyParam.AsDouble := PDouble(AddrValue)^
                                  else
                                    SetScaledParam(KeyParam, PInt64(AddrValue)^, fi^.fdDataScale);
                                SQL_FLOAT: KeyParam.AsDouble := PSingle(AddrValue)^;
                                SQL_DOUBLE: KeyParam.AsDouble := PDouble(AddrValue)^;
                                SQL_BOOLEAN, IB_SQL_BOOLEAN: KeyParam.AsBoolean := PBoolean(AddrValue)^;
                              else
                                case tf.DataType of
                                  ftGuid: KeyParam.AsGuid := PGuid(AddrValue)^;
                                  ftString:
                                    KeyParam.AsString := DecodeString(PAnsiChar(AddrValue),
                                      Length(PAnsiChar(AddrValue)), StringFieldCodePage(tf));
                                  ftWideString:
                                    KeyParam.AsWideString := DecodeString(FIBByteString(PAnsiChar(AddrValue)),
                                      StringFieldCodePage(tf));
                                  ftDate: KeyParam.AsDateTime := IntDateToDateTime(PInteger(AddrValue)^);
                                  // the bookmark keeps the field buffer format (msecs)
                                  ftTime: KeyParam.AsTime := PInteger(AddrValue)^ / MSecsPerDay;
                                  ftDateTime:
                                    KeyParam.AsDateTime := TimeStampToDateTime
                                      (MSecsToTimeStamp(PDouble(AddrValue)^));
                                  ftBCD, ftFMTBcd: KeyParam.AsBcd := PBcd(AddrValue)^;
                                end;
                              end;
                            end;
                        end;
                    end; // for

                  if RefreshAround(FQBookMark, PFIBBookMark(BookMark)^.bRecordNumber) then
                    begin
                      MoveBy(PFIBBookMark(BookMark)^.bActiveRecord - ActiveRecord);
                      FCurrentRecord := PFIBBookMark(BookMark)^.bRecordNumber;
                    end
                  else
                    Inc(FLockResync);
                end;
            end;

        end
    end;
  except
    EnableControls;
    EnableScrollEvents;
    Exclude(FRunState, drsInGotoBookMark);
    raise
  end;
end;

procedure TFIBCustomDataSet.InternalHandleException;
begin
  if Assigned(Classes.ApplicationHandleException) then
    Classes.ApplicationHandleException(Self);
end;

procedure TFIBCustomDataSet.TryDesignPrepare;
var
  ForceConnect: Boolean;
  SavedLoginPrompt: Boolean;
begin
  if Assigned(Database) then
    begin
      ForceConnect := not Database.Connected;
      SavedLoginPrompt := Database.UseLoginPrompt;
      try
        if not Database.Connected then
          try
            Database.UseLoginPrompt := false;
            Database.Connected := True;
          except
            Database.UseLoginPrompt := SavedLoginPrompt;
            Exit
          end;
        if Assigned(Transaction) and Transaction.InTransaction then
          Prepare
        else if Assigned(Transaction) then
          if Transaction.InTransaction then
            begin
              Prepare;
            end
          else
            begin
              Transaction.StartTransaction;
              Prepare
            end;
      finally
        Database.UseLoginPrompt := SavedLoginPrompt;
        if ForceConnect and Database.Connected then
          Database.Connected := false
      end;
    end;

end;

procedure TFIBCustomDataSet.InternalInitFieldDefs;
var
  DataType: TFieldType;
  Size: Integer;
  i, FieldNo: Integer;
  Name: string;
  isSmallInt: Boolean;
  FieldPrecision: Integer;

  RelFieldName, RelTabName: string;
  fi: TFIBFieldInfo;
  tf: TField;
begin
  if drsInClone in FRunState then
    Exit;
  if not Prepared then
    begin
      if not(csDesigning in ComponentState) then
        Prepare
      else
        begin
          TryDesignPrepare;
        end;
      Exit;
    end;
  FieldDefs.BeginUpdate;
  try
    // Destroy any previously existing information...
    FieldDefs.Clear;
    for i := 0 to FQSelect.Current.Count - 1 do
      with FQSelect.Current[i].Data^ do
        begin
          // Get the field name
          Name := FQSelect.Current[i].AliasName;
          Size := 0;
          FieldPrecision := 0;
          case SQLType and not 1 of
            // All VARCHAR's must be converted to strings before recording
            // their values
            SQL_VARYING, SQL_TEXT:
              begin
                Size := sqllen;
                DataType := ftString;
                if Byte(SqlSubType) in Database.UnicodeCharSets then
                  begin
    {$IFNDEF UNICODE_TO_STRING_FIELDS}
                    DataType := ftWideString;
    {$ELSE}
                    DataType := ftString;
    {$ENDIF}
                    if not IsSysField(FQSelect.Current[i].SqlName) or not Database.ReturnDeclaredFieldSize then
                      Size := Size div Database.BytesInUnicodeChar
                        (Byte(SqlSubType));
                  end;
                tf := FindField(Name);
                if (tf <> nil) and (tf.Size <> Size) then
                  tf.Size := Size;

                if (psUseGuidField in PrepareOptions) and (Size = 16) then
                  begin
                    RelTabName := FQSelect.Current[i].RelationName;
                    RelFieldName := FQSelect.Current[i].SqlName;
                    fi := TableInfoCache.GetFieldInfo(Database, RelTabName, RelFieldName, false);
                    if Assigned(fi) and fi.CanBeGUID then
                      begin
                        DataType := ftGuid;
                        if (tf <> nil) then
                          tf.Size := 38;
                      end
                  end;

              end;
            // All Doubles/Floats should be cast to doubles.
            //
            SQL_DOUBLE, SQL_FLOAT:
              begin
                DataType := ftFloat;
              end;

            // SQL_LONG = 4 bytes
            SQL_SHORT, SQL_LONG:
              if (sqlscale < 0) then
                DataType := ftFloat
              else
                begin
                  isSmallInt := (sqllen <> 4) and ((FindField(Name) = nil) or (FindField(Name) is TSmallintField));
                  if psUseBooleanField in PrepareOptions then
                    begin
                      RelTabName := FQSelect.Current[i].RelationName;
                      RelFieldName := FQSelect.Current[i].SqlName;
                      if RelTabName = 'FIB$FIELDS_INFO' then
                        fi := nil
                      else
                        fi := TableInfoCache.GetFieldInfo(Database, RelTabName, RelFieldName, false);
                    end
                  else
                    begin
                      fi := nil;
                    end;
                  if ((fi <> nil) and fi.CanBeBoolean) then
                    DataType := ftBoolean
                  else
                    begin
                      tf := FindField(Name);
                      if Assigned(tf) and (tf.DataType = ftBoolean) then
                        DataType := ftBoolean
                      else if isSmallInt then
                        DataType := ftSmallint
                      else
                        DataType := ftInteger;
                    end;
                end;
            SQL_INT64:
              begin
                if (sqlscale = 0) then
                  begin
                    if psUseLargeIntField in PrepareOptions then
                      DataType := ftLargeint
                    else
                      DataType := ftBCD
                  end
                else if (sqlscale >= -4) or (psSQLINT64ToBCD in PrepareOptions) then
                  begin
                    DataType := ftBCD;
                    Size := -sqlscale;
                    tf := FindField(Name);
                    if tf <> nil then
                      if tf.Size <> Size then
                        tf.Size := Size;
                  end
                else
                  DataType := ftFloat;
              end;

            // SQL_DATE = 8 bytes
            SQL_TIMESTAMP: DataType := ftDateTime;
            SQL_TYPE_TIME: DataType := ftTime;
            SQL_TYPE_DATE: DataType := ftDate;
            // SQL_BLOB = variable
            SQL_BLOB:
              with Database do
                begin
                  Size := SizeOf(TISC_QUAD);
                  if (SqlSubType = 1) or (MemoSubTypesActive and IsMemoSubtype(SqlSubType)) then
                    begin
                      if (NeedUTFEncodeDDL and IsUnicodeConnect) and (Byte(sqlscale) in UnicodeCharSets) then
                        DataType := ftWideMemo
                      else
                        DataType := ftMemo
                    end
                  else
                    DataType := ftBlob;
                end;
            // SQL_ARRAY = variable

            SQL_ARRAY:
              begin
                Size := SizeOf(TISC_QUAD);
                DataType := ftBytes;
              end;
            SQL_INT128:
              begin
                DataType := ftFMTBcd;
                Size := -sqlscale;
                // NUMERIC/DECIMAL(38) or INT128 (sub type 0), which has up to 39 digits
                if SqlSubType = 0 then
                  FieldPrecision := 39
                else
                  FieldPrecision := 38;
              end;
            // DECFLOAT has a floating scale; half of the digits are fractional, see TFIBFMTBCDField
            SQL_DEC16:
              begin
                DataType := ftFMTBcd;
                Size := 8;
                FieldPrecision := 16;
              end;
            SQL_DEC34:
              begin
                DataType := ftFMTBcd;
                Size := 17;
                FieldPrecision := 34;
              end;
            SQL_TIME_TZ, SQL_TIME_TZ_EX: DataType := ftTime;
            SQL_TIMESTAMP_TZ, SQL_TIMESTAMP_TZ_EX: DataType := ftDateTime;
            IB_SQL_BOOLEAN, SQL_BOOLEAN: DataType := ftBoolean;
            else
              DataType := ftUnknown;
          end;
          FieldNo := i + 1;
          if DataType <> ftUnknown then
            begin
              if DataType = ftGuid then
                begin
                  with TFieldDef.Create(FieldDefs, Name, DataType, 38, false, FieldNo) do
                    InternalCalcField := false
                end
              else
                with TFieldDef.Create(FieldDefs, Name, DataType, Size, false, FieldNo) do
                  begin
                    InternalCalcField := false;
                    if FieldPrecision > 0 then
                      Precision := FieldPrecision;
                  end;
            end;
        end;
  finally
    FieldDefs.EndUpdate;
  end
end;

procedure TFIBCustomDataSet.InternalInitRecord(Buffer: TRecordBuffer);
var
  i: Integer;
begin
  FillChar(Buffer[0], FRecordBufferSize, #0);
  for i := 1 to FFieldDescrList.Capacity do
    PFIBRecordData(Buffer)^.rdFields[i].fdIsNull := True;
end;

procedure TFIBCustomDataSet.SetBeforeFetchRecord(Value: TFIBFetchRecordEvent);
begin
  FBeforeFetchRecord := Value;
  if Assigned(FBeforeFetchRecord) then
    FQSelect.OnSQLFetch := DoOnSelectFetch
  else
    FQSelect.OnSQLFetch := nil
end;

procedure TFIBCustomDataSet.DoOnSelectFetch(RecordNumber: Integer; var StopFetching: Boolean);
begin
  if Assigned(FBeforeFetchRecord) then
    FBeforeFetchRecord(QSelect, RecordNumber, StopFetching);
end;

procedure TFIBCustomDataSet.InternalLast;
var
  iCurScreenState: Integer;
begin
  case FCacheModelOptions.CacheModelKind of
    cmkStandard:
      if (FQSelect.Eof) then
        begin
          if FRecordCount > 0 then
            FCurrentRecord := FRecordCount
          else
            FCurrentRecord := -1 // For Append
        end
      else
        begin
          ChangeScreenCursor(iCurScreenState);
          Include(FRunState, drsInFetchingAll);
          try
            try
              while (FQSelect.Next <> nil) do
                begin
                  FetchRecordToCache(FQSelect, FRecordCount);
                  Inc(FRecordCount);
                end;
            except
              try
                GetPriorRecord;
                GetPriorRecords;
              except
              end;
              raise;
            end;
          finally
            Exclude(FRunState, drsInFetchingAll);
            FCurrentRecord := FRecordCount;
            RestoreScreenCursor(iCurScreenState);
          end;
        end;
    cmkLimitedBufferSize:
      begin
        if State = dsInsert then
          begin
            FCurrentRecord := FPartition^.EndPartRecordNo + 1;
            Exit;
          end
        else if FPartition^.IncludeEof then
          begin
            FCurrentRecord := FPartition^.EndPartRecordNo + 1;
            Exit;
          end;

        ClearFieldStreamList;
        FQCurrentSelect.Close;
        if FQSelectDesc.Open then
          FQSelectDesc.Close;
        FQCurrentSelect := FQSelectDesc;

        FQCurrentSelect.Params.AssignValues(FQSelect.Params);
        FQCurrentSelect.ExecQuery;

        FPartition^.BeginPartRecordNo := MaxInt div 2;
        FPartition^.EndPartRecordNo := FPartition^.BeginPartRecordNo - 1;

        FCurrentRecord := FPartition^.EndPartRecordNo;
        ChangeScreenCursor(iCurScreenState);
        try
          FRecordCount := 0;
          try
            while FQCurrentSelect.Next <> nil do
              begin
                FetchRecordToCache(FQCurrentSelect, FCurrentRecord);
                Dec(FCurrentRecord);
                Dec(FPartition^.BeginPartRecordNo);
                if (FPartition^.EndPartRecordNo - FPartition^.BeginPartRecordNo +
                  1 >= FCacheModelOptions.FBufferChunks) then
                  Break;
              end;
          finally
            // the fetched records stay usable after a fetch error
            FCurrentRecord := FPartition^.EndPartRecordNo + 1;
            FRecordCount := FPartition^.EndPartRecordNo - FPartition^.BeginPartRecordNo + 1;
            FPartition^.IncludeBof := false;
            FPartition^.IncludeEof := True;
          end;
        finally
          RestoreScreenCursor(iCurScreenState);
        end;
      end;
  end;
end;

function TFIBCustomDataSet.MasterBlobChanged(const ParamName: string; Field: TField): Boolean;
var
  Index: Integer;
  Sent, Current: TMemoryStream;
  s: TStream;
begin
  Index := -1;
  if FMasterBlobs <> nil then
    Index := FMasterBlobs.IndexOf(ParamName);
  if Index < 0 then
    Exit(True);
  Sent := TMemoryStream(FMasterBlobs.Objects[Index]);
  Current := nil;
  s := Field.DataSet.CreateBlobStream(Field, bmRead);
  try
    // the size is known without reading the BLOB
    Result := s.Size <> Sent.Size;
    if not Result and (Sent.Size > 0) then
      begin
        Current := TMemoryStream.Create;
        Current.LoadFromStream(s);
        Result := not CompareMem(Current.Memory, Sent.Memory, Integer(Sent.Size));
      end;
  finally
    Current.Free;
    s.Free;
  end;
end;

procedure TFIBCustomDataSet.SetMasterBlobParam(Param: TFIBXSQLVAR; Field: TField);
var
  Index: Integer;
  Sent: TMemoryStream;
  s: TStream;
begin
  Sent := TMemoryStream.Create;
  try
    s := Field.DataSet.CreateBlobStream(Field, bmRead);
    try
      Sent.LoadFromStream(s);
    finally
      s.Free;
    end;
    Param.LoadFromStream(Sent);
  except
    Sent.Free;
    raise;
  end;
  if FMasterBlobs = nil then
    FMasterBlobs := TStringList.Create(True);
  Index := FMasterBlobs.IndexOf(Param.Name);
  if Index >= 0 then
    FMasterBlobs.Delete(Index);
  FMasterBlobs.AddObject(Param.Name, Sent);
end;

function TFIBCustomDataSet.MasterFieldsChanged: Boolean;
var
  pc, i: Integer;
  cur_param: TFIBXSQLVAR;
  cur_field: TField;
  FieldInfo: PFIBFieldDescr;
  ZoneData: Pointer;

  function MasParamChanged: Boolean;
  begin
    Result := false;
    if (cur_field <> nil) then
      begin
        Result := cur_field.IsNull xor cur_param.IsNull;
        if not Result then
          if ActiveTimeZoneData(cur_field, FieldInfo, ZoneData) then
            Result := TimeZoneParamChanged(cur_param, FieldInfo, ZoneData)
          else
            case cur_field.DataType of
              ftString, ftWideString: Result := (cur_param.AsString <> cur_field.AsString);
              ftSmallint, ftInteger, ftWord, ftBoolean: Result := (cur_param.AsLong <> cur_field.AsInteger);
              ftFloat, ftCurrency: Result := (cur_param.AsDouble <> cur_field.AsFloat);
              ftBCD:
                if (cur_field is TFIBBCDField) and (TFIBBCDField(cur_field).Size = 0) then
                  Result := (cur_param.AsInt64 <> TFIBBCDField(cur_field).AsInt64)
                else
                  Result := CompareBCD(cur_param.AsBcd, TFIBBCDField(cur_field).AsBcd) <> 0;

              ftDate: Result := (cur_param.AsDate <> cur_field.asDateTime);
              ftDateTime: Result := (cur_param.asDateTime <> cur_field.asDateTime);
              ftTime: Result := (cur_param.AsTime <> cur_field.asDateTime);
              ftGuid: Result := not IsEqualGUIDs(cur_param.AsGuid, TFIBGuidField(cur_field).AsGuid);
              ftLargeint: Result := cur_param.AsInt64 <> TFIBLargeIntField(cur_field).AsLargeInt;
              ftFMTBcd: Result := BcdCompare(cur_param.AsBcd, cur_field.AsBcd) <> 0;
              // the parameter frees its value after the execute, the copy sent is compared
              ftBlob: Result := not cur_field.IsNull and MasterBlobChanged(cur_param.Name, cur_field);
            end;
      end;
  end;

begin
  Result := QSelect.MacroChanged;
  if Result then
    begin
      QSelect.ApplyMacro;
      Exit;
    end;
  pc := Params.Count - 1;
  if (DataSource <> nil) and (DataSource.DataSet <> nil) and (pc >= 0) then
    begin
      for i := 0 to pc do
        begin
          cur_param := Params[i];
          if IsMasParamName(cur_param.Name) then
            cur_field := DataSource.DataSet.FindField
              (FastCopy(cur_param.Name, 5, MaxInt))
          else
            cur_field := DataSource.DataSet.FindField(cur_param.Name);
          Result := MasParamChanged;
          if Result then
            Exit;
        end;
      pc := QSelect.OnlySrvParams.Count - 1;
      for i := 0 to pc do
        begin
          cur_param := QSelect.FindParam(QSelect.OnlySrvParams[i]);
          if cur_param = nil then
            Continue;
          if IsMasParamName(cur_param.Name) then
            cur_field := DataSource.DataSet.FindField
              (FastCopy(cur_param.Name, 5, MaxInt))
          else
            cur_field := DataSource.DataSet.FindField(cur_param.Name);

          Result := MasParamChanged;
          if Result then
            Exit;
        end
    end;
end;

procedure TFIBCustomDataSet.SetParamsFromMaster;
var
  pc, i: Integer;
  cur_param: TFIBXSQLVAR;
  cur_field: TField;
  FieldInfo: PFIBFieldDescr;
  ZoneData: Pointer;

  procedure SetFieldValue;
  begin
    if (cur_field <> nil) then
      begin
        if (cur_field.IsNull) then
          cur_param.IsNull := True
        else if ActiveTimeZoneData(cur_field, FieldInfo, ZoneData) then
          CacheToTimeZoneParam(cur_param, FieldInfo, ZoneData)
        else
          case cur_field.DataType of
            ftWideString: cur_param.Value := cur_field.Value;
            ftString: cur_param.AsString := cur_field.AsString;
            ftSmallint, ftInteger, ftWord, ftBoolean: cur_param.AsLong := cur_field.AsInteger;
            ftFloat, ftCurrency: cur_param.AsDouble := cur_field.AsFloat;
            ftBCD:
              if (cur_field is TFIBBCDField) and (TFIBBCDField(cur_field).Size = 0) then
                cur_param.AsInt64 := TFIBBCDField(cur_field).AsInt64
              else
                cur_param.AsBcd := TFIBBCDField(cur_field).AsBcd;
            ftDate: cur_param.AsDate := cur_field.asDateTime;
            ftDateTime: cur_param.asDateTime := cur_field.asDateTime;
            ftTime: cur_param.AsTime := cur_field.asDateTime;
            ftGuid: cur_param.AsGuid := TFIBGuidField(cur_field).AsGuid;
            ftLargeint: cur_param.AsInt64 := TFIBLargeIntField(cur_field).AsLargeInt;
            ftFMTBcd: cur_param.AsBcd := cur_field.AsBcd;
            ftBlob: SetMasterBlobParam(cur_param, cur_field);
            else
              FIBError(feNotSupported, [CmpFullName(Self)]);
          end;
      end;
  end;

begin
  pc := Params.Count - 1;
  if (DataSource <> nil) and (DataSource.DataSet <> nil) and (pc >= 0) then
    begin
      for i := 0 to pc do
        begin
          cur_param := Params[i];
          if IsMasParamName(cur_param.Name) then
            cur_field := DataSource.DataSet.FindField
              (FastCopy(cur_param.Name, 5, MaxInt))
          else
            cur_field := DataSource.DataSet.FindField(cur_param.Name);
          SetFieldValue
        end;
      pc := QSelect.OnlySrvParams.Count - 1;
      for i := 0 to pc do
        begin
          cur_param := QSelect.FindParam(QSelect.OnlySrvParams[i]);
          if cur_param = nil then
            Continue;
          if IsMasParamName(cur_param.Name) then
            cur_field := DataSource.DataSet.FindField
              (FastCopy(cur_param.Name, 5, MaxInt))
          else
            cur_field := DataSource.DataSet.FindField(cur_param.Name);
          SetFieldValue
        end
    end;
end;

procedure TFIBCustomDataSet.InternalDoBeforeOpen;
begin
  if psAskRecordCount in PrepareOptions then
    FAllRecordCount := RecordCountFromSrv
  else
    FAllRecordCount := 0;
end;

procedure TFIBCustomDataSet.InternalOpen;
var
  iCurScreenState: Integer;
  i, j: Integer;
  ForceCreateFields: Boolean;
  SavedCalcFields: array of TField;
  CalcField: TField;
begin
  if drsInClone in FRunState then
    begin
      PrepareBookMarkSize;
      FOpen := True;
      Exit;
    end;
  ChangeScreenCursor(iCurScreenState);
  try
    FCountUpdatesPending := 0;
    if FQSelect.MacroChanged then
      SQLChanging(QSelect);
    if not FPrepared or not FQSelect.Prepared then
      Prepare;
    if FieldDefs.Count = 0 then
      InternalInitFieldDefs;
    SetParamsFromMaster;
    if (FQSelect.SQLType = SQLSelect) or (FQSelect.SQLType = SQLSelectForUpdate) then
      begin
        ForceCreateFields := drsForceCreateCalcFields in FRunState;
        Exclude(FRunState, drsForceCreateCalcFields);
        if HasDefaultFields then
          CreateFields
        else if ForceCreateFields then
          begin
            // Only fields made by CreateCalcField count as automatic ones
            for i := 0 to FieldCount - 1 do
              if not(Fields[i].FieldKind in [fkCalculated, fkLookup]) then
                begin
                  ForceCreateFields := false;
                  Break;
                end;
            if ForceCreateFields then
              begin
                // TDataSet.CreateFields does nothing while any field exists (XE6+),
                // so detach the calculated fields and append them after the data fields
                SetLength(SavedCalcFields, FieldCount);
                for i := FieldCount - 1 downto 0 do
                  begin
                    SavedCalcFields[i] := Fields[i];
                    SavedCalcFields[i].DataSet := nil;
                  end;
                try
                  try
                    CreateFields;
                  except
                    // Back to the state before Open, so that the next Open retries
                    DestroyFields;
                    Include(FRunState, drsForceCreateCalcFields);
                    raise;
                  end;
                finally
                  for CalcField in SavedCalcFields do
                    CalcField.DataSet := Self;
                end;
                // Before XE6 the flag was computed while the calculated fields were attached
                SetHasDefaultFields(True);
              end;
          end;

        InitDataSetSchema;
        BindFields(True);
  {$IFDEF SUPPORT_ARRAY_FIELD}
        PrepareStreamFields;
  {$ENDIF}
        if BlobFieldCount > 0 then
          for i := 0 to Pred(FieldCount) do
            if Fields[i] is TFIBBlobField then
              TFIBBlobField(Fields[i]).FSubType := FQSelect[Fields[i].FieldName].AsXSQLVAR^.SqlSubType
            else if Fields[i] is TFIBMemoField then
              TFIBMemoField(Fields[i]).FSubType := FQSelect[Fields[i].FieldName].AsXSQLVAR^.SqlSubType;

        FQCurrentSelect := FQSelect;
        FCurrentRecord := -1;
        if FCacheModelOptions.FCacheModelKind = cmkLimitedBufferSize then
          begin
            if not Assigned(FPartition) then
              GetMem(FPartition, SizeOf(TFIBRecordsPartition));
            FPartition^.BeginPartRecordNo := -1;
            FPartition^.EndPartRecordNo := -1;
            FPartition^.IncludeBof := True;
            FPartition^.IncludeEof := false;
          end;

        InternalDoBeforeOpen;
        if not FCachedActive then
          begin
            FQSelect.ExecQuery;
            FOpen := FQSelect.Open;
          end
        else
          FOpen := True;

        (*
        * Initialize offsets, buffer sizes, etc...
        * 1. Initially FRecordSize is just the "RecordDataLength".
        * 2. Allocate a "model" buffer and do a dummy fetch
        * 3. After the dummy fetch, FRecordSize will be appropriately
        *    adjusted to reflect the additional "weight" of the field
        *    data.
        * 4. Set up the FCalcFieldsOffset, FStreamsBufferOffset and FRecordBufferSize.
        * 5. Re-allocate the model buffer, accounting for the new
        *    FRecordBufferSize.
        * 6. Finally, calls to AllocRecordBuffer will work!.
      *)
        FStreamsBufferOffset := FRecordSize;
        FCalcFieldsOffset := FStreamsBufferOffset + (StreamFieldCount * SizeOf(TFIBFieldStream));
        FRecordBufferSize := FCalcFieldsOffset + CalcFieldsSize;
        FBlockReadSize := FBlockReadSize + (StreamFieldCount * SizeOf(TFIBFieldStream));

        FBufferChunkSize := DWORD(FRecordBufferSize * FCacheModelOptions.FBufferChunks);
        FCalcFieldsSavedCache := poCacheCalcFields in Options;
        if FCalcFieldsSavedCache then
          FRecordsCache := TFIBRecordsCache.Create(FCacheModelOptions.FBufferChunks,
            FRecordBufferSize, FBlockReadSize + CalcFieldsSize, FStringFieldCount)
        else
          FRecordsCache := TFIBRecordsCache.Create(FCacheModelOptions.FBufferChunks,
            FRecordBufferSize, FBlockReadSize, FStringFieldCount);
        FRecordsCache.CreateNewBlock;
        FRecordsCache.SaveChangeLog := FCachedUpdates;
        j := 1;
        for i := 0 to Pred(FFieldDescrList.Capacity) do
          if FFieldDescrList[i].fdIsSeparateString then
            begin
              FRecordsCache.SetStrOffset(j, FFieldDescrList[i].fdDataOfs -
                DiffSizesRecData, FFieldDescrList[i].fdDataSize);
              Inc(j);
            end;
        FBPos := 0;
        FOBPos := 0;
        FBEnd := 0;
        FOBEnd := 0;
      end
    else
      begin
        FQSelect.ExecQuery;
        UpdateFieldsProps;
        Exit;
      end;

    if (Filter <> '') and not Assigned(FFilterParser) then
      ExprParserCreate(FastTrim(Filter), FilterOptions);

    if (psGetOrderInfo in PrepareOptions) or (CacheModelOptions.CacheModelKind = cmkLimitedBufferSize) then
      PrepareAdditionalInfo;
    PrepareBookMarkSize;
    if CacheModelOptions.CacheModelKind = cmkLimitedBufferSize then
      PrepareAdditionalSelects;
  finally
    RestoreScreenCursor(iCurScreenState);
  end;
  UpdateFieldsProps;
end;

procedure TFIBCustomDataSet.InternalPost;
var
  Qry: TFIBQuery;
  Buff: TRecordBuffer;
  iCurScreenState: Integer;
  bInserting: Boolean;
  R: Integer;
  NeedMoveRec: Boolean;
begin
  CheckEditState;

  if not(drsInCacheRefresh in FRunState) then
    inherited InternalPost;
  ChangeScreenCursor(iCurScreenState);

  if (State = dsInsert) then
    begin
      bInserting := True;
      Qry := FQInsert;
    end
  else
    begin
      bInserting := false;
      Qry := FQUpdate;
    end;

  if State = dsEdit then
    NeedMoveRec := NeedMoveRecordToOrderPos
  else
    begin
      // dsInsert
      NeedMoveRec := Sorted and ((poKeepSorting in Options) or
        (FCacheModelOptions.CacheModelKind = cmkLimitedBufferSize));
    end;

  Buff := GetActiveBuf;
  UpdateFieldStreams(Buff, ufsCheckIsNull, false, false);
  try
    with PFIBRecordData(Buff)^ do
      begin
        if bInserting then
          begin
            if not(drsInCacheRefresh in FRunState) then
              begin
                TFIBCachedUpdateStatus(rdFlags) := cusInserted;
              end;
            with PFIBRecordData(Buff)^ do
              begin
                R := GetRealRecNo;
                if (R > 0) and (GetBookmarkFlag(Buff) <> bfEOF) then
                  begin
                    rdRecordNumber := R - 1;
                  end
                else
                  begin
                    case FCacheModelOptions.CacheModelKind of
                      cmkStandard: rdRecordNumber := FRecordCount;
                      cmkLimitedBufferSize: rdRecordNumber := FPartition^.EndPartRecordNo + 1;
                    end;
                  end;
              end;
            FCurrentRecord := rdRecordNumber;
          end
        else
          begin
            if not(drsInCacheRefresh in FRunState) then
              begin
                // the new values are not in the database yet
                rdFlags := Byte(rdFlags and not cfAppliedToDatabase);
                case TFIBCachedUpdateStatus(rdFlags and 7) of
                  cusUnmodified:
                    begin
                      TFIBCachedUpdateStatus(rdFlags) := cusModified;
                    end;
                  cusUninserted:
                    begin
                      TFIBCachedUpdateStatus(rdFlags) := cusInserted;
                      Dec(FDeletedRecords);
                    end;
                end
              end
          end;
      end;
    if (not CachedUpdates) and not(drsInCacheRefresh in FRunState) then
      begin
        case FCacheModelOptions.CacheModelKind of
          cmkStandard:
            try
              if bInserting then
                begin
                  if UniDirectional then
                    FRecordsCache.Insert(FCurrentRecord mod BufferChunks)
                  else
                    FRecordsCache.Insert(FCurrentRecord);
                end;
              InternalPostRecord(Qry, Buff);
            except
              if bInserting and (FCurrentRecord <= FRecordCount) then
                FRecordsCache.CancelInsert(FCurrentRecord + 1);
              raise;
            end;
          cmkLimitedBufferSize:
            begin
              if not(drsInCacheRefresh in FRunState) then
                InternalPostRecord(Qry, Buff);
              if NeedMoveRec or (not(drsInCacheRefresh in FRunState) and (poRefreshAfterPost in FOptions)) then
                DoInternalRefresh(FQRefresh, Buff, NeedMoveRec);
              if bInserting then
                FFilteredCacheInfo.NonVisibleRecords.IncValues(GetRealRecNo, 1);
              Exit;
            end;
        end;
      end
    else
      begin
        if CachedUpdates and not(drsInCacheRefresh in FRunState) and
          (bInserting or (CachedStatus(PFIBRecordData(Buff)^.rdRecordNumber) in [cusUnmodified, cusUninserted])) then
          Inc(FCountUpdatesPending);
        if bInserting then
          begin
            FRecordsCache.Insert(FCurrentRecord);
          end;
        WriteRecordCache(PFIBRecordData(Buff)^.rdRecordNumber, Buff);
      end;
    if bInserting then
      begin
        Inc(FRecordCount);
        Inc(FAllRecordCount);
      end;

    if NeedMoveRec then
      begin
        if IsVisible(Buff) then
          Include(FRunState, drsInMoveRecord);
        // Wait dsBrowse
      end
    else if not(poKeepSorting in Options) then
      FSortFields := Null;
  finally
    RestoreScreenCursor(iCurScreenState);
  end;
  if bInserting then
    FFilteredCacheInfo.NonVisibleRecords.IncValues(GetRealRecNo, 1);
end;

procedure TFIBCustomDataSet.DoInternalRefresh(Qry: TFIBQuery; Buff: Pointer; ForceFullRefresh: Boolean);
var
  i: Integer;
begin
  if FCacheModelOptions.FCacheModelKind = cmkLimitedBufferSize then
    begin
      if not ForceFullRefresh or (State = dsInsert) then
        SaveOldBuffer(Buff);
      if InternalRefreshRow(Qry, Buff) then
        begin
          if ForceFullRefresh or NeedMoveRecordToOrderPos then
            InternalFullRefresh(false, false);
        end
      else
        begin
          if State in [dsEdit, dsInsert] then
            begin
              for i := 0 to Pred(FieldCount) do
                if not Fields[i].IsBlob then
                  begin
                    Fields[i].Value := Fields[i].OldValue;
                  end;
              // For FullRefresh^^^^
            end;
          InternalFullRefresh(false, false);
        end;
    end
  else
    begin
      InternalRefreshRow(Qry, Buff);
      if Sorted and (poKeepSorting in Options) then
        begin
          if NeedMoveRecordToOrderPos then
            begin
              MoveRecordToOrderPos;
              if FLockResync > 0 then
                Dec(FLockResync);
            end;
          FCurrentRecord := Recno - 1
        end;
      if not(State in [dsEdit, dsInsert]) then
        if dcForceMasterRefresh in DetailConditions then
          RefreshMasterDS;
    end;
end;

procedure TFIBCustomDataSet.InternalRefresh;
begin
  inherited;
  DoInternalRefresh(FQRefresh, Pointer(ActiveBuffer), false);
end;

procedure TFIBCustomDataSet.InternalSetToRecord(Buffer: TRecordBuffer);
begin
  case GetBookmarkFlag(Buffer) of
    bfCurrent: FCurrentRecord := PFIBRecordData(Buffer)^.rdRecordNumber;
    bfInserted: FCurrentRecord := PFIBRecordData(Buffer)^.rdRecordNumber - 1;
  end;
end;

function TFIBCustomDataSet.IsCursorOpen: Boolean;
begin
  Result := FOpen;
end;

function TFIBCustomDataSet.ExtLocate(const KeyFields: string; const KeyValues: Variant; Options: TFIBExtLocateOptions): Boolean;
var
  VarArray: TFIBVariantArray;
begin
  CastVariantToArray(KeyValues, VarArray);
  case FCacheModelOptions.FCacheModelKind of
    cmkLimitedBufferSize: Result := InternalLocateForLimCache(KeyFields, VarArray, Options);
    else
      Result := InternalLocate(KeyFields, VarArray, Options, True, lkStandard, True);
  end;
end;

function TFIBCustomDataSet.Lookup(const KeyFields: string; const KeyValues: Variant; const ResultFields: string): Variant;
var
  CurBookmark: TBookMark;
  rl: Boolean;
  VarArray: array of Variant;
  LookupQuery: TFIBQuery;
  OldRecno: Integer;
begin
  if IsEmptyStr(ResultFields) then
    begin
      Result := Null;
      Exit;
    end;
  Inc(FSimpleBookmark);
  CurBookmark := BookMark;
  DisableControls;
  try
    if VarIsArray(KeyValues) then
      VarArray := KeyValues
    else
      begin
        SetLength(VarArray, 1);
        VarArray[0] := KeyValues;
      end;
    case FCacheModelOptions.FCacheModelKind of
      cmkStandard:
        begin
          rl := InternalLocate(KeyFields, VarArray, [], True, lkStandard, True);
          if rl then
            begin
              if PosCh(';', ResultFields) <> 0 then
                Result := FieldValues[ResultFields]
              else
                Result := FBN(ResultFields).Value
            end
          else
            Result := Null;
        end;
      cmkLimitedBufferSize:
        begin
          OldRecno := GetRealRecNo;
          rl := InternalLocate(KeyFields, VarArray, [eloInFetchedRecords], True);
          if rl then
            Result := FieldValues[ResultFields]
          else
            begin
              LookupQuery := CreateInternalQuery('QLookUp');
              LookupQuery.OrderClause := '';
              try
                begin
                  rl := InternalLocateForLimCache(KeyFields, VarArray, [], lkStandard, LookupQuery);
                  if rl then
                    Result := LookupQuery[ResultFields].Value
                  else
                    Result := Null;
                end
              finally
                LookupQuery.Free;
              end;
            end;
          if GetRealRecNo <> OldRecno then
            begin
              MoveBy(OldRecno - GetRealRecNo);
            end;
        end;
      else
        Result := Null;
    end;
  finally
    if FCacheModelOptions.FCacheModelKind = cmkStandard then
      BookMark := CurBookmark;
    Dec(FSimpleBookmark);
    EnableControls;
  end;

end;

procedure TFIBCustomDataSet.SetBookmarkData(Buffer: {$IFDEF C30}TRecBuf{$ELSE}TRecordBuffer{$ENDIF}; Data: {$IFDEF C30}TBookMark{$ELSE}Pointer{$ENDIF});
var
  Rno: Integer;
begin
  if Data <> nil then
    begin
      Rno := FRecordsCache.RecordByBookMark(PFIBBookMark(Data).bRecordNumber);
      PFIBRecordData(Buffer)^.rdRecordNumber := Rno
    end;
end;

procedure TFIBCustomDataSet.SetBookmarkFlag(Buffer: TRecordBuffer; Value: TBookmarkFlag);
begin
  if (PFIBRecordData(Buffer)^.rdBookmarkFlag = bfInserted) and (Value = bfEOF) then
    case FCacheModelOptions.CacheModelKind of
      cmkStandard: PFIBRecordData(Buffer)^.rdRecordNumber := FRecordCount;
      cmkLimitedBufferSize: PFIBRecordData(Buffer)^.rdRecordNumber := FPartition^.EndPartRecordNo + 1
    end;

  PFIBRecordData(Buffer)^.rdBookmarkFlag := Value;
end;

type
  THackQuery = class(TFIBQuery);

procedure TFIBCustomDataSet.SetCachedUpdates(Value: Boolean);
begin
  if Value <> FCachedUpdates then
    begin
      if not Value and FCachedUpdates and Active then
        CancelUpdates;
      if (not(csReading in ComponentState)) and Value then
        begin
          CheckDatasetClosed(' change CachedUpdates mode ');
          if FCacheModelOptions.FCacheModelKind = cmkLimitedBufferSize then
            FIBError(feCantUseLimitedCache, [CmpFullName(Self)]);
        end;
      FCachedUpdates := Value;
      THackQuery(FQSelect).FAutoCloseOnTransactionEnd := not FCachedUpdates and
        not(poDontCloseAfterEndTransaction in Options);
    end;
end;

procedure TFIBCustomDataSet.SetOnEndScroll(Event: TDataSetNotifyEvent);
begin
  if Assigned(Event) then
    begin
      CreateScrollTimer;
      FScrollTimer.Interval := WaitEndMasterInterval;
    end
  else
    begin
      FScrollTimer.Free;
      FScrollTimer := nil;
    end;
  FOnEndScroll := Event
end;

procedure TFIBCustomDataSet.SetDataSource(Value: TDataSource);
begin
  if IsLinkedTo(Value) then
    FIBError(feCircularReference, [CmpFullName(Self)]);
  if FSourceLink <> nil then
    FSourceLink.DataSource := Value;
end;

procedure TFIBCustomDataSet.SetOptions(Value: TFIBDataSetOptions);
begin
  FOptions := Value;
{$IFDEF OBSOLETE_PROPS}
  Exclude(FOptions, poAllowChangeSqls);
{$ENDIF}
  if poStartTransaction in FOptions then
    begin
      QSelect.Options := QSelect.Options + [qoStartTransaction];
      QUpdate.Options := QUpdate.Options + [qoStartTransaction];
      QDelete.Options := QDelete.Options + [qoStartTransaction];
      QInsert.Options := QInsert.Options + [qoStartTransaction];
    end
  else
    begin
      QSelect.Options := QSelect.Options - [qoStartTransaction];
      QUpdate.Options := QUpdate.Options - [qoStartTransaction];
      QDelete.Options := QDelete.Options - [qoStartTransaction];
      QInsert.Options := QInsert.Options - [qoStartTransaction];
    end;

  if poNoForceIsNull in FOptions then
    begin
      QSelect.Options := QSelect.Options + [qoNoForceIsNull];
      QUpdate.Options := QUpdate.Options + [qoNoForceIsNull];
      QDelete.Options := QDelete.Options + [qoNoForceIsNull];
      QInsert.Options := QInsert.Options + [qoNoForceIsNull];
    end
  else
    begin
      QSelect.Options := QSelect.Options - [qoNoForceIsNull];
      QUpdate.Options := QUpdate.Options - [qoNoForceIsNull];
      QDelete.Options := QDelete.Options - [qoNoForceIsNull];
      QInsert.Options := QInsert.Options - [qoNoForceIsNull];
    end;

  THackQuery(FQSelect).FAutoCloseOnTransactionEnd := not FCachedUpdates and
    not(poDontCloseAfterEndTransaction in Options);

end;

// The field list is generated, not persistent; also correct while the dataset is inactive
function TFIBCustomDataSet.HasDefaultFields: Boolean;
begin
{$IFDEF C27}
  // Same as the deprecated TDataSet.DefaultFields
  Result := (FieldOptions.AutoCreateMode <> acExclusive) or not (lcPersistent in Fields.LifeCycles);
{$ELSE}
  Result := not Active and (FieldCount = 0) or inherited DefaultFields;
{$ENDIF}
end;

procedure TFIBCustomDataSet.SetHasDefaultFields(Value: Boolean);
begin
{$IFDEF C27}
  // Same as the deprecated TDataSet.SetDefaultFields
  if Value then
    Fields.LifeCycles := [lcAutomatic]
  else
    Fields.LifeCycles := [lcPersistent];
{$ELSE}
  SetDefaultFields(Value);
{$ENDIF}
end;

// Filter works

procedure TFIBCustomDataSet.SetFiltered(Value: Boolean);
begin
  FFilteredCacheInfo.NonVisibleRecords.Clear;
  FFilteredCacheInfo.AllRecords := -1;
  if Assigned(FFilterParser) and (FFilterParser.ExpressionText <> Filter) then
    Filter := Filter;
  inherited SetFiltered(Value);
  RefreshFilters
end;

procedure TFIBCustomDataSet.ExprParserCreate(const Text: string; Options: TFilterOptions);
const
  FldTypeMap: TFieldMap = (ord(ftUnknown), ord(ftString), ord(ftSmallint),
    ord(ftInteger), ord(ftWord), ord(ftBoolean), ord(ftFloat), ord(ftFloat),
    ord(ftBCD), ord(ftDate), ord(ftTime), ord(ftDateTime), ord(ftBytes),
    ord(ftVarBytes), ord(ftInteger), ord(ftBlob), ord(ftBlob), ord(ftBlob),
    ord(ftBlob), ord(ftBlob), ord(ftBlob), ord(ftBlob), ord(ftUnknown),
    ord(ftString), ord(ftWideString), ord(ftLargeint), ord(ftADT), ord(ftArray),
    ord(ftUnknown), ord(ftUnknown), ord(ftUnknown), ord(ftUnknown),
    ord(ftUnknown), ord(ftUnknown), ord(ftUnknown), ord(ftGuid), ord(ftUnknown),
    ord(ftUnknown)
    , ord(ftUnknown), ord(ftUnknown), ord(ftUnknown), ord(ftUnknown)
    , ord(ftUnknown), ord(ftUnknown), ord(ftUnknown), ord(ftUnknown),
    ord(ftUnknown), ord(ftUnknown), ord(ftUnknown)
{$IFDEF C21}
    , ord(ftUnknown), ord(ftUnknown), ord(ftUnknown)
{$ENDIF}
{$IFDEF C37}
    , ord(ftUnknown)
{$ENDIF}
  );

var
  CalcFieldsList: TList;
  WideFieldsList: TList;
  FieldItem: Pointer;
  i: Integer;
  OldParser: TFIBExpressionParser;
begin
  OldParser := FFilterParser;
  CalcFieldsList := TList.Create;
  WideFieldsList := TList.Create;
  Include(FRunState, drsDontCheckInactive);
  try
    for i := 0 to Pred(FieldCount) do
      if Fields[i].FieldKind = fkCalculated then
        begin
          CalcFieldsList.Add(Fields[i]);
          Fields[i].FieldKind := fkInternalCalc;
        end;
    // VCL converts literals compared with ftString fields to the system code page: keep them Unicode
    for i := 0 to Pred(FieldCount) do
      if (Fields[i].DataType = ftString) and not IsSystemCodePage(StringFieldCodePage(Fields[i])) then
        begin
          WideFieldsList.Add(Fields[i]);
          THackField(Fields[i]).SetDataType(ftWideString);
        end;
    if IsBlank(Text) then
      FFilterParser := nil
    else
      FFilterParser := TFIBExpressionParser.Create(Self, FastTrim(Text), Options,
        [poExtSyntax], '', nil, FldTypeMap, StrToDateFmt, SQLMaskCompare);
    OldParser.Free;
  finally
    for FieldItem in CalcFieldsList do
      TField(FieldItem).FieldKind := fkCalculated;
    for FieldItem in WideFieldsList do
      THackField(FieldItem).SetDataType(ftString);
    Exclude(FRunState, drsDontCheckInactive);
    CalcFieldsList.Free;
    WideFieldsList.Free;
  end;
end;

procedure TFIBCustomDataSet.SetFilterData(const Text: string; Options: TFilterOptions);
begin
  if Active then
    begin
      CheckBrowseMode;
      if not Assigned(FFilterParser) or (FFilterParser.ExpressionText <> Text) or (FilterOptions <> Options) then
        ExprParserCreate(Text, Options)
    end
  else
    FreeAndNil(FFilterParser);
  FFilteredCacheInfo.NonVisibleRecords.Clear;
  FFilteredCacheInfo.AllRecords := -1;
  inherited SetFilterText(Text);
  inherited SetFilterOptions(Options);
  if Active and Filtered then
    First;
end;

procedure TFIBCustomDataSet.SetFilterOptions(Value: TFilterOptions);
begin
  SetFilterData(Filter, Value);
end;

procedure TFIBCustomDataSet.SetFilterText(const Value: string);
begin
  SetFilterData(Value, FilterOptions);
end;

// While OnValidate runs, GetFieldData returns the new value from Buffer.
// TField.Validate is not used: its Pointer overload keeps Buffer after the call
// and the next validation of the field reads that stale pointer.
procedure TFIBCustomDataSet.DoFieldValidate(Field: TField; Buffer: Pointer);
var
  OldBuffer: TFIBDataBuffer;
  OldField: TField;
  OldRec, OldLength: Integer;
  WasValidating: Boolean;
begin
  if Assigned(Field.OnValidate) then
    begin
      // save the state of an outer validation: OnValidate may set other fields
      WasValidating := drsInFieldValidate in FRunState;
      OldBuffer := FValidatingFieldBuffer;
      OldField := FValidatedField;
      OldRec := FValidatedRec;
      // SetFieldData uses the value length after OnValidate, reading the field
      // from the record (OldValue for instance) changes it
      if Field is TFIBStringField then
        OldLength := TFIBStringField(Field).FValueLength
      else if Field is TFIBWideStringField then
        OldLength := TFIBWideStringField(Field).FValueLength
      else
        OldLength := 0;
      Include(FRunState, drsInFieldValidate);
      try
        FValidatingFieldBuffer := Buffer;
        FValidatedField := Field;
        FValidatedRec := ActiveRecord;
        Field.OnValidate(Field);
      finally
        if not WasValidating then
          Exclude(FRunState, drsInFieldValidate);
        FValidatingFieldBuffer := OldBuffer;
        FValidatedField := OldField;
        FValidatedRec := OldRec;
        if Field is TFIBStringField then
          TFIBStringField(Field).FValueLength := OldLength
        else if Field is TFIBWideStringField then
          TFIBWideStringField(Field).FValueLength := OldLength;
      end;
    end;
end;

{$IFDEF C24}
procedure TFIBCustomDataSet.SetFieldData(Field: TField; Buffer: TValueBuffer);
begin
  SetFieldData(Field, Pointer(Buffer))
end;
{$ENDIF}

// A scaled number stored in an INTEGER or SMALLINT column
function ScaledLong(Value: Int64): Long;
begin
  if (Value > High(Long)) or (Value < Low(Long)) then
    FIBError(feInvalidDataConversion, [nil]);
  Result := Long(Value);
end;

function ScaledShort(Value: Int64): Short;
begin
  if (Value > High(Short)) or (Value < Low(Short)) then
    FIBError(feInvalidDataConversion, [nil]);
  Result := Short(Value);
end;

procedure TFIBCustomDataSet.SetFieldData(Field: TField; Buffer: Pointer);
var
  Buff, TmpBuff: TRecordBuffer;
  BoolValue, L: Integer;
  FieldInfo: TFIBFieldInfo;
  sp: Boolean;
  fi: PFIBFieldDescr;
  ValueCopy: TFIBDataBuffer;
  ValueStack: array [0 .. 255] of Byte;

  // OnValidate gets a private copy of the new value, which is then stored:
  // Buffer can be the I/O buffer shared by all the fields of the dataset and
  // OnValidate overwrites it when it reads or sets another field
  function CopyValue: TFIBDataBuffer;
  var
    Size, L: Integer;
    fi: PFIBFieldDescr;
  begin
    fi := FFieldDescrList[Field.FieldNo - 1];
    // the copy is read as field data (DataSize) and as record data (fdDataSize)
    Size := Field.DataSize;
    if Size < fi^.fdDataSize then
      Size := fi^.fdDataSize;
    // L is the number of bytes of Buffer which SetFieldData uses
    if Field is TFIBBooleanField then
      L := Field.DataSize
    else if (fi^.fdDataType = SQL_VARYING) or (fi^.fdDataType = SQL_TEXT) then
      begin
        if (Field.DataType = ftGuid) or fi^.fdIsDBKey then
          L := fi^.fdDataSize
        else if (drsInFieldAsData in FRunState) and (Field is TFIBWideStringField) then
          L := TFIBWideStringField(Field).FValueLength
        else if (Field is TFIBStringField) and ((drsInFieldAsData in FRunState) or TFIBStringField(Field)
          .FInSetAsString) then
            L := TFIBStringField(Field).FValueLength
          else
            begin
              L := 0;
              while (L < Size) and (PAnsiChar(Buffer)[L] <> #0) do
                Inc(L);
            end;
      end
    else
      case fi^.fdDataType of
        // converted from the field data type
        SQL_FLOAT, SQL_LONG, SQL_SHORT, SQL_INT64, SQL_INT128, SQL_DEC16,
          SQL_DEC34, SQL_TIME_TZ_EX, SQL_TIMESTAMP_TZ_EX:
          L := Field.DataSize;
        else
          L := fi^.fdDataSize;
      end;
    if L > Size then
      L := Size;
    if Size < SizeOf(ValueStack) then
      Result := TFIBDataBuffer(@ValueStack)
    else
      GetMem(Result, Size + 1);
    Move(Buffer^, Result^, L);
    FillChar(PAnsiChar(Result)[L], Size + 1 - L, 0);
  end;

  // Zero is an ordinary byte of a value whose length is known, as in binary data
  function IsEmptyString: Boolean;
  begin
    if (Field is TFIBStringField) and
      (TFIBStringField(Field).FInSetAsString or (drsInFieldAsData in FRunState)) then
      Result := TFIBStringField(Field).FValueLength = 0
    else if (Field is TFIBWideStringField) and (drsInFieldAsData in FRunState) then
      Result := TFIBWideStringField(Field).FValueLength = 0
    else
      Result := PAnsiChar(Buffer)[0] = #0;
  end;

begin
  CheckActive;
  Buff := GetActiveBuf;
  if Buff = nil then
    Buff := Pointer(ActiveBuffer);
  if Field.FieldNo < 0 then
    begin
      TmpBuff := Buff + FCalcFieldsOffset + Field.Offset;
      Boolean(TmpBuff[0]) := LongBool(Buffer);
      if Boolean(TmpBuff[0]) then
        if (Field is TFIBStringField) then
          begin
            if TFIBStringField(Field).FInSetAsString then
              L := TFIBStringField(Field).FValueLength
            else
              L := Integer(Q_StrLen(Buffer));
            if L > Field.DataSize - 1 then
              L := Field.DataSize - 1;

            Move(Buffer^, TmpBuff[1], L);
            FillChar(TmpBuff[L + 1], Field.DataSize - L, 0);
          end
        else
          begin
            Move(Buffer^, TmpBuff[1], Field.DataSize);
          end;
    end
  else
    begin
      CheckEditState;
      ValueCopy := nil;
      try
        if Assigned(Field.OnValidate) and (Field.FieldNo > 0) and (Field.FieldNo <= FRecordFieldCount) then
          begin
            if Buffer <> nil then
              begin
                ValueCopy := CopyValue;
                Buffer := ValueCopy;
              end;
            DoFieldValidate(Field, Buffer);
            // OnValidate could change the record buffers
            Buff := GetActiveBuf;
            if Buff = nil then
              Buff := Pointer(ActiveBuffer);
          end;
        with PFIBRecordData(Buff)^ do
          begin
            if (Field.FieldNo > 0) and (Field.FieldNo <= FRecordFieldCount) then
              begin
                sp := false;

                if (Buffer <> nil) and not(drsInCacheRefresh in FRunState) and IsEmptyString and
                  ((Field is TFIBStringField) and TFIBStringField(Field)
                  .FEmptyStrToNull or (Field is TFIBWideStringField) and
                  TFIBWideStringField(Field).FEmptyStrToNull) then
                  begin
                    FieldInfo := TableInfoCache.GetFieldInfo(Database,
                      GetRelationTableName(Field), GetRelationFieldName(Field), false);
                    sp := not((FieldInfo <> nil) and (FieldInfo.DefaultValue = '') and FieldInfo.DefaultValueEmptyString and
                      (not QSelect[Field.FieldName].ServerNullable))
                  end;
                if (Buffer = nil) or sp then
                  begin
                    rdFields[Field.FieldNo].fdIsNull := True;
                    fi := FFieldDescrList[Field.FieldNo - 1];
                    if fi^.fdIsSeparateString then
                      PInteger(@Buff[fi^.fdDataOfs])^ := 0;
                  end
                else
                  begin
                    fi := FFieldDescrList[Field.FieldNo - 1];
                    if Field is TFIBBooleanField then
                      begin
                        BoolValue := PWord(Buffer)^;
                        Move(BoolValue, Buff[fi.fdDataOfs], fi.fdDataSize)
                      end
                    else
                      begin
                        if (fi^.fdDataType = SQL_VARYING) or (fi^.fdDataType = SQL_TEXT) then
                          begin
                            if (Field.DataType = ftGuid) or fi^.fdIsDBKey then
                              L := fi^.fdDataSize
                            else if (drsInFieldAsData in FRunState) then
                              begin
                                if Field is TFIBStringField then
                                  L := TFIBStringField(Field).FValueLength
                                else
                                  L := TFIBWideStringField(Field).FValueLength;
                                if L > fi.fdDataSize then
                                  L := fi.fdDataSize;
                              end
                            else
                              begin
                                if (Field is TFIBStringField) and TFIBStringField(Field).FInSetAsString then
                                  L := TFIBStringField(Field).FValueLength
                                else
                                  L := Integer(Q_StrLen(Buffer));
                                if L > fi.fdDataSize then
                                  L := fi.fdDataSize;

                                if (Field.DataType = ftGuid) or fi^.fdIsDBKey then
                                  L := fi^.fdDataSize
                                else if (poTrimCharFields in FOptions) then
                                  begin
                                    while (L > 0) and (PAnsiChar(Buffer)[L - 1] = ' ') do
                                      Dec(L);
                                  end;
                              end;

                            if fi^.fdIsSeparateString then
                              begin
                                PInteger(@Buff[fi^.fdDataOfs])^ := L;
                                Move(Buffer^, Buff[fi^.fdDataOfs + SizeOf(Integer)], L);
                                if (L < fi.fdDataSize) then
                                  PAnsiChar(Buff)[fi^.fdDataOfs + SizeOf(Integer) + L] := #0
                              end
                            else
                              begin
                                Move(Buffer^, Buff[fi^.fdDataOfs], L);
                                if (L < fi.fdDataSize) then
                                  FillChar(PAnsiChar(Buff)[fi^.fdDataOfs + L], fi.fdDataSize - L, 0);
                              end;
                          end
                        else
                          case fi^.fdDataType of
                            SQL_FLOAT: PSingle(@Buff[fi^.fdDataOfs])^ := PDouble(Buffer)^;
                            SQL_LONG:
                              if fi^.fdDataScale <> 0 then
                                PLong(@Buff[fi^.fdDataOfs])^ := ScaledLong(Round(PDouble(Buffer)^ * E10[-fi^.fdDataScale]))
                              else
                                PLong(@Buff[fi^.fdDataOfs])^ := PLong(Buffer)^;
                            SQL_SHORT:
                              if fi^.fdDataScale <> 0 then
                                PShort(@Buff[fi^.fdDataOfs])^ := ScaledShort(Round(PDouble(Buffer)^ * E10[-fi^.fdDataScale]))
                              else
                                PShort(@Buff[fi^.fdDataOfs])^ := PShort(Buffer)^;
                            SQL_INT64:
                              if (fi^.fdDataScale < -4) and not(psSQLINT64ToBCD in PrepareOptions) then
                                PDouble(@Buff[fi^.fdDataOfs])^ := PDouble(Buffer)^
                              else
                                PInt64(@Buff[fi^.fdDataOfs])^ := PInt64(Buffer)^;
                            SQL_INT128, SQL_DEC16, SQL_DEC34:
                              if not FBBcdToRaw(TBcd(Buffer^), fi^.fdDataType,
                                fi^.fdDataScale, @Buff[fi^.fdDataOfs]) then
                                FIBError(feInvalidDataConversion, [nil]);
                            SQL_TIME_TZ_EX:
                              begin
                                // a value without time zone is stored in the session time zone
                                if rdFields[Field.FieldNo].fdIsNull then
                                  PISC_TIME_TZ_EX(@Buff[fi^.fdDataOfs])^.time_zone := FBSessionZoneID;
                                FBMSecsToTimeTZ(PInteger(Buffer)^, PISC_TIME_TZ_EX(@Buff[fi^.fdDataOfs])^);
                              end;
                            SQL_TIMESTAMP_TZ_EX:
                              begin
                                if rdFields[Field.FieldNo].fdIsNull then
                                  PISC_TIMESTAMP_TZ_EX(@Buff[fi^.fdDataOfs])^.time_zone := FBSessionZoneID;
                                FBMSecsToTimeStampTZ(PDouble(Buffer)^, PISC_TIMESTAMP_TZ_EX(@Buff[fi^.fdDataOfs])^);
                              end;
                            else
                              Move(Buffer^, Buff[fi^.fdDataOfs], fi.fdDataSize);
                          end;
                      end;
                    rdFields[Field.FieldNo].fdIsNull := false;
                    if (TFIBCachedUpdateStatus(rdFlags and 7) = cusUnmodified) and not(drsInCacheRefresh in FRunState) then
                      begin
                        if State = dsInsert then
                          TFIBCachedUpdateStatus(rdFlags) := cusInserted
                        else
                          TFIBCachedUpdateStatus(rdFlags) := cusModified;
                      end;
                    SetModified(True);
                  end;
              end;
          end;
      finally
        if Pointer(ValueCopy) <> @ValueStack then
          FreeMem(ValueCopy);
      end;
    end;
  if not(State in [dsCalcFields, dsFilter, dsNewValue]) then
    DataEvent(deFieldChange, TFIBDataEventInfo(Field));
end;

procedure TFIBCustomDataSet.SetRealRecNo(Value: Integer; ToCenter: Boolean = false);
var
  RValue: Integer;
  OldRecno: Integer;
begin
  CheckBrowseMode;
  if (Value < 1) then
    RValue := 0
  else
    begin
      if FCacheModelOptions.FCacheModelKind = cmkStandard then
        begin
          if Value > FRecordCount then
            begin
              InternalLast;
              RValue := Min(FRecordCount, Value);
            end
          else
            RValue := Value - 1;
        end
      else
        begin
          // only for internal use
          RValue := Value - 1;
          if (RValue > FPartition.EndPartRecordNo) or (RValue < FPartition.BeginPartRecordNo) then
            Exit;
        end;
    end;
  OldRecno := GetRealRecNo;
  if Eof or Bof or (Value <> OldRecno) then
    begin
      DoBeforeScroll;
      FCurrentRecord := RValue;
      if ToCenter then
        Resync([rmCenter])
      else
        Resync([]);
      if FCacheModelOptions.FCacheModelKind = cmkStandard then
        begin
          if Value < 1 then
            begin
              MoveBy(-1); // BOF
              DoAfterScroll;
              Exit;
            end
          else if Value > FRecordCount then
            begin
              MoveBy(1); // EOF
              DoAfterScroll;
              Exit;
            end;
        end;
      if not ToCenter and (RValue - OldRecno <= BufferCount - ActiveRecord) then
        SetRecordPosInBuffer(ActiveRecord + RValue - OldRecno + 1);
      DoAfterScroll;
    end;
end;

procedure TFIBCustomDataSet.SetRecNo(Value: Integer);
begin
  if poVisibleRecno in Options then
    SetVisibleRecno(Value)
  else
    SetRealRecNo(Value);
end;

function TFIBCustomDataSet.Translate(Src, Dest: PAnsiChar; ToOem: Boolean): Integer;
begin
  if Src <> nil then
    begin
      // SysUtils.StrCopy(PAnsiChar) is deprecated (XE4+); Src may be Dest
      Result := Integer(Q_StrLen(Src));
      Move(Src^, Dest^, Result + 1);
    end
  else
    Result := 0;
end;

// Array support

{$IFDEF SUPPORT_ARRAY_FIELD}
// Array fields keep their value in a TFIBArrayStream until Post, like BLOB fields

procedure TFIBCustomDataSet.PrepareStreamFields;
var
  i: Integer;
begin
  FArrayFieldCount := 0;
  for i := 0 to FieldCount - 1 do
    if Fields[i] is TFIBArrayField then
      begin
        TFIBArrayField(Fields[i]).FStreamIndex := BlobFieldCount + FArrayFieldCount;
        Inc(FArrayFieldCount);
      end;
end;

function TFIBCustomDataSet.GetFieldArray(Field: TField): TFIBArray;
begin
  Result := QSelect[Field.FieldName].ArrayInfo;
  if Result = nil then
    FIBError(feNotIsArrayField, [Field.FieldName]);
end;

// Whole array of Field in Buffer (ArraySize bytes), False for NULL
function TFIBCustomDataSet.ReadArrayBuffer(Field: TField; Buffer: PAnsiChar): Boolean;
var
  Stream: TStream;
begin
  Result := not Field.IsNull;
  if not Result then
    Exit;
  Stream := CreateBlobStream(Field, bmRead);
  try
    Result := Stream.Size > 0;
    if Result then
      begin
        Stream.Position := 0;
        Stream.ReadBuffer(Buffer^, GetFieldArray(Field).ArraySize);
      end;
  finally
    Stream.Free;
  end;
end;

procedure TFIBCustomDataSet.WriteArrayBuffer(Field: TField; Buffer: PAnsiChar);
var
  Stream: TStream;
begin
  Stream := CreateBlobStream(Field, bmWrite);
  try
    if Buffer <> nil then
      Stream.WriteBuffer(Buffer^, GetFieldArray(Field).ArraySize);
  finally
    Stream.Free;
  end;
end;

function TFIBCustomDataSet.ArrayFieldValue(Field: TField): Variant;
var
  Arr: TFIBArray;
  Buffer: TFIBDataBuffer;
begin
  Result := Null;
  if not Assigned(Field) then
    Exit;
  Arr := GetFieldArray(Field);
  Buffer := nil;
  FIBAlloc(Buffer, 0, Arr.ArraySize);
  try
    if ReadArrayBuffer(Field, PAnsiChar(Buffer)) then
      Result := Arr.BufferToVariant(PAnsiChar(Buffer));
  finally
    FIBAlloc(Buffer, 0, 0);
  end;
end;

procedure TFIBCustomDataSet.SetArrayValue(Field: TField; Value: Variant);
var
  Buffer: TFIBDataBuffer;
begin
  CheckEditState;
  if not Assigned(Field) then
    Exit;
  // an empty stream is NULL
  if VarIsEmpty(Value) or VarIsNull(Value) then
    begin
      WriteArrayBuffer(Field, nil);
      Exit;
    end;
  Buffer := nil;
  FIBAlloc(Buffer, 0, GetFieldArray(Field).ArraySize);
  try
    GetFieldArray(Field).VariantToBuffer(Value, PAnsiChar(Buffer));
    WriteArrayBuffer(Field, PAnsiChar(Buffer));
  finally
    FIBAlloc(Buffer, 0, 0);
  end;
end;

function TFIBCustomDataSet.GetElementFromValue(Field: TField; Indexes: array of Integer): Variant;
var
  Arr: TFIBArray;
  Buffer: TFIBDataBuffer;
begin
  Result := Null;
  if not Assigned(Field) then
    Exit;
  Arr := GetFieldArray(Field);
  Buffer := nil;
  FIBAlloc(Buffer, 0, Arr.ArraySize);
  try
    if ReadArrayBuffer(Field, PAnsiChar(Buffer)) then
      Result := Arr.GetBufferElement(PAnsiChar(Buffer), Indexes)
    else
      Arr.CheckIndexes(Indexes);
  finally
    FIBAlloc(Buffer, 0, 0);
  end;
end;

procedure TFIBCustomDataSet.SetArrayElementValue(Field: TField; Value: Variant; Indexes: array of Integer);
var
  Arr: TFIBArray;
  Buffer: TFIBDataBuffer;
begin
  CheckEditState;
  if not Assigned(Field) then
    Exit;
  Arr := GetFieldArray(Field);
  Buffer := nil;
  FIBAlloc(Buffer, 0, Arr.ArraySize);
  try
    if not ReadArrayBuffer(Field, PAnsiChar(Buffer)) then
      Arr.InitBuffer(PAnsiChar(Buffer));
    Arr.SetBufferElement(PAnsiChar(Buffer), Indexes, Value);
    WriteArrayBuffer(Field, PAnsiChar(Buffer));
  finally
    FIBAlloc(Buffer, 0, 0);
  end;
end;
{$ENDIF}

function TFIBDataSet.DoStoreActive: Boolean;
begin
  Result := Active and (Database.StoreConnected or not(csDesigning in ComponentState))
end;

(*
  * Support routines
*)

function RecordDataLength(n: Integer): Long;
begin
  Result := SizeOf(TFIBRecordData) + ((n - 1) * SizeOf(TFIBFieldData));
end;

(*
  * It allows you to remove a record from a
  * DataSet without deleting it.
  *
  * "Remove" the current record from FromDS. (It marks the record deleted
  * without causing a post.
*)
procedure FilterOut(FromDS: TFIBCustomDataSet);
var
  BufferFrom: TRecordBuffer;
begin
  with FromDS do
    begin
      CheckDatasetOpen(' do delete from cache ');
      DisableControls;
      try
        BufferFrom := GetActiveBuf;
        if Assigned(BufferFrom) then
          begin
            TFIBCachedUpdateStatus(PFIBRecordData(BufferFrom)^.rdFlags) := cusDeletedApplied;
            Inc(FDeletedRecords);
            WriteRecordCache(PFIBRecordData(BufferFrom)^.rdRecordNumber, BufferFrom);
            SetCurrentRecord(ActiveRecord);
            Resync([]);
          end;
      finally
        EnableControls;
      end;
    end;
end;

(*
  * Do a quick sort on the current Result set in the data set.
  * If bFetchAll, then ensure that all records are fetched before doing
  * the sort.
  * Fields is a list of the fields to sort on.
  * Ordering is a list of booleans specifying DESC or ASC (False, True)
  *
  * Based on randomized quick sort from
*)

procedure FastSort(DataSet: TFIBCustomDataSet; aFields: array of TField; Ordering: array of Boolean);

  function Compare1(Num: Integer; F: TField; aOrdering: Boolean; y: Variant; var x: Variant): Integer;
  var
    SortOrder: Integer;
  begin
    x := DataSet.RecordFieldValue(F, Num + 1);
    if aOrdering then
      SortOrder := 1
    else
      SortOrder := -1;
    Result := DataSet.CompareFieldValues(F, x, y) * SortOrder;
  end;

  function Compare(Num, FCount: Integer; y: array of Variant; var x1: array of Variant): Integer;
  var
    SortOrder: Integer;
    FCur: Integer;
  begin
    Result := 0;
    for FCur := 0 to FCount do
    begin
      x1[FCur] := DataSet.RecordFieldValue(aFields[FCur], Num + 1);
      if Ordering[FCur] then
        SortOrder := 1
      else
        SortOrder := -1;

      Result := DataSet.CompareFieldValues(aFields[FCur], x1[FCur], y[FCur]) * SortOrder;
      if Result <> 0 then
        Exit;
    end;
  end;

  procedure QuickSort1(L, R: Integer; F: TField; aOrdering: Boolean);
  var
    i, j: Integer;
    p, V, V1: Variant;
  begin
    repeat
      i := L;
      j := R;
      p := DataSet.RecordFieldValue(F, ((L + R) shr 1) + 1);
      repeat
        while (i < DataSet.FRecordCount) and (Compare1(i, F, aOrdering, p, V) < 0) do
          Inc(i);
        while (j >= 0) and (Compare1(j, F, aOrdering, p, V1) > 0) do
          Dec(j);
        if i <= j then
          begin
            if (i <> j) and (V <> V1) then
              DataSet.FRecordsCache.SwapRecords(i, j);
            Inc(i);
            Dec(j);
          end;
      until i > j;
      if L < j then
        QuickSort1(L, j, F, aOrdering);
      L := i;
    until i >= R;
  end;

  procedure QuickSort(L, R: Integer);
  var
    i, j: Integer;
    p: array of Variant;
    V: array of Variant;
    V1: array of Variant;
    FCur, FCount: Integer;
  begin
    FCount := Integer(High(aFields)); // the sort fields of Sort
    SetLength(p, FCount + 1);
    SetLength(V, FCount + 1);
    SetLength(V1, FCount + 1);
    repeat
      i := L;
      j := R;
      for FCur := 0 to FCount do
        p[FCur] := DataSet.RecordFieldValue(aFields[FCur], ((L + R) shr 1) + 1);
      repeat
        while (i < DataSet.FRecordCount) and (Compare(i, FCount, p, V) < 0) do
          Inc(i);
        while (j >= 0) and (Compare(j, FCount, p, V1) > 0) do
          Dec(j);
        if i <= j then
          begin
            if (i <> j) and not EasyCompareVarArray1(V, V1, FCount) then
              DataSet.FRecordsCache.SwapRecords(i, j);
            Inc(i);
            Dec(j);
          end;
      until (i > j);
      if L < j then
        QuickSort(L, j);
      L := i;
    until i >= R;
  end;

begin
  if DataSet.FRecordCount < 2 then
    Exit;
  if High(aFields) = 0 then
    QuickSort1(0, DataSet.FRecordCount - 1, aFields[0], Ordering[0])
  else
    QuickSort(0, DataSet.FRecordCount - 1);
end;

procedure Sort(DataSet: TFIBCustomDataSet; aFields: array of const; Ordering: array of Boolean);
var
  SortFieldCount, i: Integer;
  SavedRecordTypes: TFIBUpdateRecordTypes;
  // ^^^ save current options
  B: TBookMark;
  tf: TField;
  iCurScreenState: Integer;

  function GetField(IndexF: Integer): TField;
  begin
    with DataSet do
      case aFields[IndexF].VType of
        vtChar:
          begin
            Result := DataSet.FindField(string(aFields[IndexF].vChar));
            if Result = nil then
              raise Exception.Create(SCantSort + IntToStr(IndexF) + ']');
          end;
        vtInteger: Result := Fields[aFields[IndexF].VInteger];
        vtObject:
          begin
            if not(aFields[IndexF].vObject is TField) or (TField(aFields[IndexF].vObject).DataSet <> DataSet) then
              raise Exception.Create(SCantSort + IntToStr(IndexF) + ']');
            Result := TField(aFields[IndexF].vObject);
          end;
        vtAnsiString:
          begin
            Result := DataSet.FindField
              (string(AnsiString(aFields[IndexF].vString)));
            if Result = nil then
              raise Exception.Create(SCantSort + IntToStr(IndexF) + ']');
          end;
        vtVariant:
          case VarType(aFields[IndexF].VVariant^) of
            varInteger, varWord, varLongWord, varInt64: Result := Fields[aFields[IndexF].VVariant^];
            varString, varOleStr, varUString:
              begin
                Result := DataSet.FindField(aFields[IndexF].VVariant^);
                if Result = nil then
                  raise Exception.Create(SCantSort + IntToStr(IndexF) + ']');
              end
            else
              raise Exception.Create(SCantSort + IntToStr(IndexF) + ']');
          end;
        vtWideString:
          begin
            Result := DataSet.FindField
              (WideString(aFields[IndexF].VWideString));
            if Result = nil then
              raise Exception.Create(SCantSort + IntToStr(IndexF) + ']');
          end;
        vtUnicodeString:
          begin
            Result := DataSet.FindField(string(aFields[IndexF].vString));
            if Result = nil then
              raise Exception.Create(SCantSort + IntToStr(IndexF) + ']');
          end
        else
          raise Exception.Create(SCantSort + IntToStr(IndexF) + ']');
      end;
  end;

var
  SortFieldList: array of TField;

begin
  if Length(aFields) = 0 then
    begin
      DataSet.FSortFields := Null;
      Exit;
    end;

  DataSet.CheckDatasetOpen(' do local sorting ');
  TFIBCustomDataSet(DataSet).ChangeScreenCursor(iCurScreenState);
  Inc(DataSet.FSimpleBookmark);
  DataSet.DisableControls;
  DataSet.DisableScrollEvents;
  try
    B := DataSet.BookMark;
    try
      DataSet.FetchAll;
      with DataSet do
        begin
          FFilteredCacheInfo.NonVisibleRecords.Clear;
          FFilteredCacheInfo.AllRecords := -1;

          SortFieldCount := Integer(Length(aFields)); // sort fields
          SetLength(SortFieldList, SortFieldCount);

          FSortFields := VarArrayCreate([0, SortFieldCount - 1, 0, 2], varVariant);
          for i := 0 to SortFieldCount - 1 do
            begin
              tf := GetField(i);
              FSortFields[i, 1] := Ordering[i];
              FSortFields[i, 2] := false; // NULLS FIRST OR LAST
              FSortFields[i, 0] := tf.FieldName;
              SortFieldList[i] := tf;
            end;
          FIsClientSorting := True;
        end;

      if DataSet.FRecordCount >= 2 then
        begin
          SavedRecordTypes := DataSet.UpdateRecordTypes;
          DataSet.UpdateRecordTypes := [cusUnmodified, cusModified, cusInserted, cusUninserted, cusDeleted];
          try
            FastSort(DataSet, SortFieldList, Ordering);
          finally
            DataSet.UpdateRecordTypes := SavedRecordTypes;
            DataSet.BookMark := B;
          end;
        end;
    except
      DataSet.FSortFields := Null;
      DataSet.FIsClientSorting := False;
      raise
    end;
  finally
    Dec(DataSet.FSimpleBookmark);
    TFIBCustomDataSet(DataSet).RestoreScreenCursor(iCurScreenState);
    DataSet.EnableScrollEvents;
    DataSet.EnableControls;
  end;
end;

// TFIBDSFieldStream
constructor TFIBDSFieldStream.Create(AField: TField; AFieldStream: TFIBFieldStream; Mode: TBlobStreamMode);
var
  DataSet: TFIBCustomDataSet;
  NeedTransaction, NeedConnection: Boolean;
begin
  FField := AField;
  FFieldStream := AFieldStream;
  if not Assigned(FFieldStream) then
  begin
    FModified := Mode = bmWrite;
    Exit;
  end;
  if AField.DataSet is TFIBCustomDataSet then
    DataSet := TFIBCustomDataSet(AField.DataSet)
  else
    DataSet := nil;
  if Assigned(DataSet) and (Mode = bmRead) then
    FOnBlobFieldRead := DataSet.FOnBlobFieldRead;
  NeedTransaction := false;
  NeedConnection := false;
  if Assigned(DataSet) then
    with DataSet do
      begin
        if CachedUpdates or (poDontCloseAfterEndTransaction in Options) then
          begin
            NeedTransaction := not Transaction.InTransaction;
            NeedConnection := not Database.Connected;
          end;
        if NeedConnection then
          Database.Open;
        if NeedTransaction then
          Transaction.StartTransaction;
      end;
  // a read stopped in OnReadBlobField raises EAbort: end what was opened here
  try
    FFieldStream.DoSeek(0, soFromBeginning, DoCallBack);
    if Mode = bmWrite then
      FFieldStream.Truncate;
  finally
    if NeedTransaction then
      DataSet.Transaction.Commit;
    if NeedConnection and (DataSet.Database.TimeOut = 0) then
      DataSet.Database.Close;
  end;
  FModified := Mode = bmWrite;
end;

destructor TFIBDSFieldStream.Destroy;
begin
  if FModified then
    begin
      FModified := false;
      if FField is TBlobField then
        begin
          if not TBlobField(FField).Modified then
            TBlobField(FField).Modified := True;
        end
      else
        // TBlobField.IsNull checks the stream when Modified, other fields keep the NULL flag
        with TFIBCustomDataSet(FField.DataSet) do
          UpdateFieldStreams(GetActiveBuf, ufsCheckIsNull, false, false, FField);
      TFIBCustomDataSet(FField.DataSet).DataEvent(deFieldChange, TFIBDataEventInfo(FField));
    end;
  inherited Destroy;
end;

procedure TFIBDSFieldStream.DoCallBack(BlobSize: Integer; BytesProcessing: Integer; var Stop: Boolean);
begin
  if not(FField is TBlobField) then
    Exit;
  if GlobalContainer <> nil then
    GlobalContainer.DoOnReadBlobField(TBlobField(FField), BlobSize, BytesProcessing, Stop);
  if Assigned(FOnBlobFieldRead) then
    FOnBlobFieldRead(TBlobField(FField), BlobSize, BytesProcessing, Stop);
end;

function TFIBDSFieldStream.Read(var Buffer; Count: LongInt): LongInt;
begin
  if not Assigned(FFieldStream) then
    Result := 0
  else if FField.DataSet.State = dsOldValue then
    Result := FFieldStream.ReadOldBuffer(Buffer, Count)
  else
    Result := FFieldStream.Read(Buffer, Count);
end;

function TFIBDSFieldStream.Seek(Offset: LongInt; Origin: Word): LongInt;
begin
  if not Assigned(FFieldStream) then
    Result := 0
  else if FField.DataSet.State = dsOldValue then
    Result := FFieldStream.SeekInOldBuffer(Offset, Origin)
  else
    Result := FFieldStream.Seek(Offset, Origin);
end;

procedure TFIBDSFieldStream.SetSize(NewSize: LongInt);
begin
  if Assigned(FFieldStream) then
    FFieldStream.SetSize(NewSize);
end;

function TFIBDSFieldStream.Write(const Buffer; Count: LongInt): LongInt;
begin
  // client calculated BLOB fields are written outside of the edit state
  if not((FField is TFIBBlobField) and TFIBBlobField(FField).FIsClientCalcField)
    and not(FField.DataSet.State in [dsEdit, dsInsert]) then
    FIBError(feNotEditing, [CmpFullName(FField.DataSet)]);
  FModified := True;
  TFIBDataSet(FField.DataSet).RecordModified(True);
  if FField is TBlobField then
    TBlobField(FField).Modified := True;
  if Assigned(FFieldStream) then
    Result := FFieldStream.Write(Buffer, Count)
  else
    Result := 0;
end;

function TFIBCustomDataSet.FieldExist(const FieldName: string; var FieldIndex: Integer): Boolean;
var
  tf: TField;
begin
  tf := FindField(FieldName);
  Result := Assigned(tf);
  if Result then
    FieldIndex := tf.Index;
end;

function TFIBCustomDataSet.FieldValue(const FieldIndex: Integer; Old: Boolean): Variant;
var
  tf: TField;
begin
  tf := Fields[FieldIndex];
  if Old and (State <> dsInsert) then
    Result := tf.OldValue
  else
    Result := tf.Value
end;

function TFIBCustomDataSet.FieldValue(const FieldName: string; Old: Boolean): Variant;
var
  tf: TField;
begin
  tf := FBN(FieldName);
  if Old then
    Result := tf.OldValue
  else
    Result := tf.Value
end;

function TFIBCustomDataSet.ParamExist(const ParamName: string; var ParamIndex: Integer): Boolean;
begin
  Result := QSelect.ParamExist(ParamName, ParamIndex);
end;

function TFIBCustomDataSet.ParamValue(const ParamIndex: Integer): Variant;
begin
  Result := QSelect.ParamValue(ParamIndex)
end;

function TFIBCustomDataSet.ParamValue(const ParamName: string): Variant;
begin
  Result := QSelect.ParamValue(ParamName)
end;

function TFIBCustomDataSet.DefMacroValue(const MacroName: string): string;
begin
  Result := QSelect.DefMacroValue(MacroName)
end;

function TFIBCustomDataSet.ParamCount: Integer;
begin
  Result := Params.Count
end;

function TFIBCustomDataSet.ParamName(ParamIndex: Integer): string;
begin
  Result := Params[ParamIndex].Name;
end;

function TFIBCustomDataSet.FieldsCount: Integer;
begin
  Result := FieldCount
end;

function TFIBCustomDataSet.FieldName(FieldIndex: Integer): string;
begin
  Result := Fields[FieldIndex].FieldName;
end;

procedure TFIBCustomDataSet.SetParamValue(const ParamIndex: Integer; aValue: Variant);
begin
  Params[ParamIndex].Value := aValue;
end;

procedure TFIBCustomDataSet.SetParamValues(const ParamValues: array of Variant);
begin
  QSelect.SetParamValues(ParamValues)
end;

procedure TFIBCustomDataSet.SetParamValues(const ParamNames: string; ParamValues: array of Variant);
begin
  QSelect.SetParamValues(ParamNames, ParamValues)
end;

function TFIBCustomDataSet.IEof: Boolean;
begin
  Result := Eof
end;

procedure TFIBCustomDataSet.INext;
begin
  Next
end;

//

procedure TFIBCustomDataSet.DoAfterEndTransaction(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);
begin
  if Assigned(FAfterEndTr) then
    FAfterEndTr(EndingTR, Action, Force);
end;

procedure TFIBCustomDataSet.DoAfterEndUpdateTransaction(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);
begin
  // the locks of poProtectedEdit end with any commit or rollback
  if (poProtectedEdit in Options) and not CachedUpdates then
    CloseProtect;
  if (Action in [TACommit, TACommitRetaining]) then
  begin
    FHaveUncommitedChanges := False
  end
  else
  begin
    FHaveRollbackedChanges := FHaveUncommitedChanges or FHaveRollbackedChanges;
    FHaveUncommitedChanges := False
  end;
  if Assigned(FAfterEndUpdTr) then
    FAfterEndUpdTr(EndingTR, Action, Force);
end;

procedure TFIBCustomDataSet.DoAfterStartTransaction(Sender: TObject);
begin
  if Assigned(FAfterStartTr) then
    FAfterStartTr(Sender);
end;

procedure TFIBCustomDataSet.DoAfterStartUpdateTransaction(Sender: TObject);
begin
  if Assigned(FAfterStartUpdTr) then
    FAfterStartUpdTr(Sender);
end;

procedure TFIBCustomDataSet.DoBeforeEndTransaction(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);
begin
  if Assigned(FBeforeEndTr) then
    FBeforeEndTr(EndingTR, Action, Force);
end;

procedure TFIBCustomDataSet.DoBeforeEndUpdateTransaction(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);
begin
  if Assigned(FBeforeEndUpdTr) then
    FBeforeEndUpdTr(EndingTR, Action, Force);
end;

procedure TFIBCustomDataSet.DoBeforeStartTransaction(Sender: TObject);
begin
  if Assigned(FBeforeStartTr) then
    FBeforeStartTr(Sender);
end;

procedure TFIBCustomDataSet.DoBeforeStartUpdateTransaction(Sender: TObject);
begin
  if Assigned(FBeforeStartUpdTr) then
    FBeforeStartUpdTr(Sender);
end;

{ TFIBGuidField }

class procedure TFIBGuidField.CheckTypeSize(Value: Integer);
begin
  if not (Value in [38, 16]) { Length(GuidString) } then
    DatabaseError(SInvalidFieldSize);
end;

constructor TFIBGuidField.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  SetLength(FBuffer, 38);
  pBuffer := @FBuffer[1]
end;

function TFIBGuidField.GetAsVariant: Variant;
begin
  if IsNull then
    Result := Null
  else
    Result := GetAsString;
end;

procedure TFIBGuidField.SetAsVariant(const Value: Variant);
var
  GuidValue: TGUID;
  sValue: string;
begin
  sValue := VarToStr(Value);
  if Length(sValue) = 0 then
    Clear
  else
    begin
      GuidValue := StringAsGuid(AnsiString(sValue));
      if DataSet is TFIBCustomDataSet then
        WriteFieldData(Self, @GuidValue, SizeOf(GuidValue))
      else
        // another dataset stores the text, as for TGuidField
        inherited SetAsString(GUIDToString(GuidValue));
    end;
end;

function TFIBGuidField.GetAsGuid: TGUID;
begin
  if not ReadFieldData(Self, pBuffer, Length(FBuffer)) then
    Result := fibGUID_NULL
  else
    Result := StringAsGuid(FBuffer)
end;

procedure TFIBGuidField.SetAsGuid(const Value: TGUID);
begin
  if IsEqualGUIDs(Value, fibGUID_NULL) then
    Clear
  else if DataSet is TFIBCustomDataSet then
    WriteFieldData(Self, @Value, SizeOf(Value))
  else
    // another dataset stores the text, as for TGuidField
    inherited SetAsString(GUIDToString(Value));
end;

procedure TFIBGuidField.SetAsString(const Value: string);
var
  GuidValue: TGUID;
begin
  if Length(Value) = 0 then
    Clear
  else
    begin
      GuidValue := StringAsGuid(AnsiString(Value));
      SetAsGuid(GuidValue)
    end;
end;

constructor TFIBCacheModelOptions.Create(Owner: TFIBCustomDataSet);
begin
  inherited Create;
  FOwner := Owner;
  FBufferChunks := BufferCacheSize
end;

procedure TFIBCacheModelOptions.SetBufferChunks(Value: Integer);
begin
  FOwner.CheckInactive;
  if (Value <= 0) then
    FBufferChunks := BufferCacheSize
  else
    FBufferChunks := Value;

  if FCacheModelKind = cmkLimitedBufferSize then
    if FBufferChunks < MinBufferChunksForLimitedCache then
      FBufferChunks := MinBufferChunksForLimitedCache

end;

procedure TFIBCacheModelOptions.SetCacheModelKind(Value: TFIBCacheModelKind);
begin
  if Value <> FCacheModelKind then
    begin
      FOwner.CheckInactive;
      case Value of
        cmkStandard:
          begin
            FreeMem(FOwner.FPartition);
            FOwner.FPartition := nil
          end;
        cmkLimitedBufferSize:
          begin
            if not(csLoading in FOwner.ComponentState) then
              if not FOwner.CanHaveLimitedCache then
                FIBError(feCantUseLimitedCache, [CmpFullName(FOwner)]);
            if FBufferChunks < MinBufferChunksForLimitedCache then
              FBufferChunks := MinBufferChunksForLimitedCache;
            if not Assigned(FOwner.FPartition) then
              begin
                GetMem(FOwner.FPartition, SizeOf(TFIBRecordsPartition));
                FOwner.FPartition^.BeginPartRecordNo := -1;
                FOwner.FPartition^.EndPartRecordNo := -1;
                FOwner.FPartition^.IncludeBof := false;
                FOwner.FPartition^.IncludeEof := false;
              end;
          end;
      end;
      FCacheModelKind := Value;
    end;
end;

function TFIBCustomDataSet.GetGroupByString: string;
begin
  Result := FQSelect.GroupByClause
end;

function TFIBCustomDataSet.GetMainWhereClause: string;
begin
  Result := FQSelect.MainWhereClause
end;

procedure TFIBCustomDataSet.SetGroupByString(const Value: string);
begin
  FQSelect.GroupByClause := Value
end;

procedure TFIBCustomDataSet.SetMainWhereClause(const Value: string);
begin
  FQSelect.MainWhereClause := Value
end;

function TFIBCustomDataSet.GetPlanClause: string;
begin
  Result := FQSelect.PlanClause
end;

procedure TFIBCustomDataSet.SetPlanClause(const Value: string);
begin
  FQSelect.PlanClause := Value
end;

{$IFDEF CSMonitor}
procedure TFIBCustomDataSet.SetCSMonitorSupport(Value: TFIBCSMonitorSupport);
begin
  FCSMonitorSupport.Assign(Value)
end;

procedure TFIBCustomDataSet.SetCSMonitorSupportToQ;
var
  i: Integer;
  ls: TList;
begin
  ls := TList.Create;
  if Assigned(FQDelete) then
    ls.Add(FQDelete);
  if Assigned(FQInsert) then
    ls.Add(FQInsert);
  if Assigned(FQRefresh) then
    ls.Add(FQRefresh);
  if Assigned(FQUpdate) then
    ls.Add(FQUpdate);
  if Assigned(FQSelect) then
    ls.Add(FQSelect);
  if Assigned(FQSelectDesc) then
    ls.Add(FQSelectDesc);
  if Assigned(FQSelectPart) then
    ls.Add(FQSelectPart);
  if Assigned(FQBookMark) then
    ls.Add(FQBookMark);
  for i := 0 to ls.Count - 1 do
    begin
      TFIBQuery(ls[i]).CSMonitorSupport.Enabled := FCSMonitorSupport.Enabled;
      TFIBQuery(ls[i]).CSMonitorSupport.IncludeDatasetDescription := FCSMonitorSupport.IncludeDatasetDescription;
    end;
  ls.Free;
end;
{$ENDIF}

const
  SQLKindNames: array [TFIBSQLKind] of string = (
    'UpdateSQL',
    'InsertSQL',
    'DeleteSQL',
    'RefreshSQL',
    'UpdateOrInsert'
  );

  StreamSignature: AnsiString = 'FIB$DATASET';
  // 8: the names are in UTF-8
  StreamVersion = 8;

function UseFormat(const sFormat: string; Scale: Integer): string;
var
  L, pD: Integer;
begin
  L := Length(sFormat);
  if (L = 0) then
    Result := sFormat
  else if (sFormat[L] = '.') then
    Result := sFormat + MakeStr('0', Scale)
  else
  begin
    pD := PosCh('.', sFormat);
    if pD = 0 then
      Result := sFormat
    else if (pD = L - 1) then
      Result := FastCopy(sFormat, 1, Pred(pD)) + '.' + MakeStr(sFormat[L], Scale)
    else
      Result := sFormat
  end;
end;

//

function TFIBCustomDataSet.GetVisibleRecno: Integer;
var
  R: Integer;
begin
  R := GetCacheRecNo;
  FFilteredCacheInfo.NonVisibleRecords.Find(R, Result);
  Result := R - Result;
end;

procedure TFIBCustomDataSet.SetVisibleRecno(Value: Integer);
var
  R, R1: Integer;
  Diff, i: Integer;
begin
  if (FFilteredCacheInfo.NonVisibleRecords.Count = 0) or (FFilteredCacheInfo.NonVisibleRecords[0] > Value) then
    SetRealRecNo(Value)
  else
  begin
    R := FFilteredCacheInfo.NonVisibleRecords[0];
    R1 := R - 1;
    for i := 1 to Pred(FFilteredCacheInfo.NonVisibleRecords.Count) do
    begin
      Diff := FFilteredCacheInfo.NonVisibleRecords[i] - R - 1;
      if Diff <> 0 then
      begin
        if R1 + Diff > Value then
          Diff := Value - R1;
        Inc(R1, Diff);
        if R1 = Value then
        begin
          R := FFilteredCacheInfo.NonVisibleRecords[i - 1] + Diff;
          Break
        end
      end;
      R := FFilteredCacheInfo.NonVisibleRecords[i];
    end;
    if R1 < Value then
    begin
      R := FFilteredCacheInfo.NonVisibleRecords.LastItem + Value - R1
    end;
    SetRealRecNo(R)
  end;
end;

function TFIBCustomDataSet.VisibleRecordCount: Integer;
var
  Buff: TRecordBuffer;
  i: Integer;
  OldCurrentRec: Integer;
begin
  if not Filtered then
    Result := RecordCount
  else
  begin
    Result := 0;
    Buff := AllocRecordBuffer;
    OldCurrentRec := FCurrentRecord;
    try
      if FFilteredCacheInfo.AllRecords <> FRecordCount then
      begin
        for i := 0 to Pred(FRecordCount) do
        begin
          FCurrentRecord := i;
          ReadRecordCache(FCurrentRecord, Buff, False);
          if IsVisible(Buff) then
            Inc(Result)
        end;
        FFilteredCacheInfo.AllRecords := FRecordCount;
        FFilteredCacheInfo.FilteredRecords := Result
      end
      else
      begin
        Result := FFilteredCacheInfo.FilteredRecords
      end
    finally
      FCurrentRecord := OldCurrentRec;
      FreeRecordBuffer(Buff);
    end;
  end;
end;

function TFIBCustomDataSet.VisibleRecnoToRecno(VisRN: Integer): Integer;
var
  i: Integer;
  VisCount: Integer;
  PredRN: Integer;
begin
  with FFilteredCacheInfo do
    if NonVisibleRecords.Count = 0 then
      Result := VisRN
    else
    begin
      VisCount := 0;
      PredRN := 0;
      for i := 0 to NonVisibleRecords.Count - 1 do
      begin
        Inc(VisCount, NonVisibleRecords[i] - PredRN - 1);
        if VisCount > VisRN then
        begin
          Result := VisRN + i;
          Exit;
        end
        else
          PredRN := NonVisibleRecords[i];
      end;
      Result := VisRN + NonVisibleRecords.Count;
    end;
end;

// UpdateObjects support

function TFIBCustomDataSet.UpdateObjectsList(KindUpdate: TUpdateKind): TList;
begin
  Result := nil;
  case KindUpdate of
    ukModify: Result := FUpdates;
    ukInsert: Result := FInserts;
    ukDelete: Result := FDeletes;
  end;
end;

function TFIBCustomDataSet.ExistActiveUpdateObjects(KindUpdate: TUpdateKind): Boolean;
var
  List: TList;
  i: TFIBListIndex;
begin
  List := UpdateObjectsList(KindUpdate);
  Result := False;
  if List = nil then
    Exit;
  for i := 0 to List.Count - 1 do
  begin
    Result := TFIBUpdateObject(List[i]).Active;
    if Result then
      Exit;
  end;
end;

procedure TFIBCustomDataSet.SynchronizeUpdateObjectsOrder(List: TList);
var
  i: Integer;
begin
  // update objects of one kind
  for i := 0 to Integer(List.Count) - 1 do
    TFIBUpdateObject(List[i]).ChangeOrderInList(i);
end;

function TFIBCustomDataSet.AddUpdateObject(Value: TFIBUpdateObject): Integer;
var
  List: TList;
  OldPos: TFIBListIndex;
begin
  Result := -1;
  if Value = nil then
    Exit;
  List := UpdateObjectsList(Value.KindUpdate);
  if List = nil then
    Exit;
  OldPos := List.IndexOf(Value);
  if OldPos = -1 then
  begin
    if Value.OrderInList < List.Count then
      List.Insert(Value.OrderInList, Value)
    else
      List.Add(Value);
  end
  else
  begin
    if Value.OrderInList < List.Count then
      List.Move(OldPos, Value.OrderInList)
    else
      List.Move(OldPos, List.Count - 1)
  end;
  SynchronizeUpdateObjectsOrder(List);
  Result := Value.OrderInList;
end;

procedure TFIBCustomDataSet.RemoveUpdateObject(Value: TFIBUpdateObject);
var
  List: TList;
begin
  if Value = nil then
    Exit;
  List := UpdateObjectsList(Value.KindUpdate);
  if List <> nil then
  begin
    List.Remove(Value);
    SynchronizeUpdateObjectsOrder(List);
  end;
end;

/// Execute UpdateObjects

procedure TFIBCustomDataSet.ExecUpdateObjects(KindUpdate: TUpdateKind; Buff: TRecordBuffer; aExecuteOrder: TFIBUpdateObjectExecuteOrder);
var
  List: TList;
  i: TFIBListIndex;
begin
  List := UpdateObjectsList(KindUpdate);
  if List.Count > 0 then
  begin
    for i := 0 to Pred(List.Count) do
      with TFIBUpdateObject(List[i]) do
        if Active and (ExecuteOrder = aExecuteOrder) and (not EmptyStrings(SQL)) and (SQL[0] <> SNoAction) then
        begin
          AutoStartUpdateTransaction;
          SetQueryParams(TFIBUpdateObject(List[i]), Buff);
          ExecQuery;

          if SQLType in [SQLSelect, SQLExecProcedure, SQLSelectForUpdate] then
          begin
            WriteRecordCache(PFIBRecordData(Buff)^.rdRecordNumber, Buff);
            InternalRefreshRow(TFIBUpdateObject(List[i]), Buff);
          end;

          FHaveUncommitedChanges := True;
        end;
  end;
end;

procedure TFIBCustomDataSet.SetDataSet_ID(Value: Integer);
begin
  if FDataSet_ID = Value then
    Exit;
  CheckDataSetClosed(' change DataSetID ');
  FDataSet_ID := Value;
  FPrepared := False;
  if Value <> 0 then
    PrepareOptions := PrepareOptions + [psApplyRepositary]
end;

procedure TFIBCustomDataSet.LoadRepositoryInfo;
begin
  DataSetInfoCache.LoadDataSetInfo(Self);
end;

procedure TFIBCustomDataSet.DoOnDeleteError(DataSet: TDataSet; E: DB.EDatabaseError; var Action: TDataAction);
begin
  if UseGlobalContainer then
    GlobalContainer.DataSetError(DataSet, deOnDeleteError, E, Action);
  if FContainer <> nil then
    FContainer.DataSetError(DataSet, deOnDeleteError, E, Action);
  if Assigned(FUserOnDeleteError) then
    FUserOnDeleteError(DataSet, E, Action);
end;

procedure TFIBCustomDataSet.DoAfterInsert;
begin

  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deAfterInsert);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deAfterInsert);
  inherited;
end;

procedure TFIBCustomDataSet.DoAfterEdit;
begin
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deAfterEdit);

  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deAfterEdit);
  inherited
end;

procedure TFIBCustomDataSet.DoBeforeRefresh;
begin
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deBeforeRefresh);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deBeforeRefresh);
  inherited;
end;

procedure TFIBCustomDataSet.DoAfterRefresh;
begin
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deAfterRefresh);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deAfterRefresh);
  inherited;
end;

procedure TFIBCustomDataSet.DoOnApplyDefaultValue(Field: TField; var Applied: Boolean);
begin
  Applied := False;
  if UseGlobalContainer then
    GlobalContainer.DoOnApplyDefaultValue(Self, Field, Applied);
  if FContainer <> nil then
    FContainer.DoOnApplyDefaultValue(Self, Field, Applied);
  if Assigned(FOnApplyDefaultValue) then
    FOnApplyDefaultValue(Self, Field, Applied);
end;

procedure TFIBCustomDataSet.DoOnCalcFields;
begin
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deOnCalcFields);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deOnCalcFields);
  inherited
end;

procedure TFIBCustomDataSet.DoOnNewRecord;
var
  i: Integer;
  de: string;
  TimeDifference: Double;
  PAR: TFIBXSQLVAR;
  DefValueApplied: Boolean;
  GuidValue: TGUID;
  Precision: Integer;
begin
  if (FAutoUpdateOptions.WhenGetGenID = wgOnNewRecord) then
    IncGenerator
  else if (FAutoUpdateOptions.WhenGetGenID = wgBeforePost) and (KeyField <> nil) then
    KeyField.Required := False;
  if Database <> nil then
    TimeDifference := Database.DifferenceTime
  else
    TimeDifference := 0;
  for i := 0 to Pred(FieldCount) do
    with Fields[i] do
    begin
      if AutoUpdateOptions.SelectGenId and (Fields[i] = KeyField) then
        Continue;
      begin
        if not FDefaultsInited then
        begin
          if FAutoUpdateOptions.ParamsToFieldsLinks.Count > 0 then
            PAR := Params.FindParam
              (FAutoUpdateOptions.ParamsToFieldsLinks.Values [Fields[i].FieldName])
          else
            PAR := nil;
          FParamsForFields[i] := PAR;
        end
        else
          PAR := FParamsForFields[i];

        if PAR <> nil then
          Fields[i].Value := PAR.Value
        else if (Fields[i] is TFIBStringField) and TFIBStringField(Fields[i]).DefaultValueEmptyString then
          asString := ''
        else if (Fields[i] is TFIBGuidField) then
        begin
          CreateGuid(GuidValue);
          TFIBGuidField(Fields[i]).asGuid := GuidValue;
        end
        else
        begin

          de := FastUpperCase(FastTrim(DefaultExpression));
          if (DefaultExpression <> '') then
            if (de = '') then
              asString := DefaultExpression
            else
            begin
              de := CutQuote(de);
              DefValueApplied := False;
              DoOnApplyDefaultValue(Fields[i], DefValueApplied);
              if not DefValueApplied then
              begin
                if de <> 'NULL' then
                  if Fields[i] is TDateTimeField then
                  begin
                    Precision := DateTimeDefFunctionPrecision(de);
                    if Precision >= 0 then
                      // the fractional digits the server default would keep
                      asDateTime := TruncateDateTimePrecision(Now - TimeDifference, Precision)
                    else if de = 'NOW' then
                      asDateTime := Now - TimeDifference
                    else if StringInArray(de, ['TODAY', 'CURRENT_DATE']) then
                      asDateTime := Trunc(Now - TimeDifference)
                    else if (de = 'TOMORROW') then
                      asDateTime := Trunc(Now - TimeDifference) + 1
                    else if (de = 'YESTERDAY') then
                      asDateTime := Trunc(Now - TimeDifference) - 1
                    else
                      asString := DefaultExpression;
                  end
                  else if (Fields[i] is TFIBStringField) then
                  begin
                    if StringInArray(de, ['USER', 'CURRENT_USER']) then
                    begin
                      asString := Database.DBParamByDPB[isc_dpb_user_name]
                    end
                    else if StringInArray(de, ['ROLE', 'CURRENT_ROLE']) then
                    begin
                      asString := Database.DBParamByDPB[isc_dpb_sql_role_name]
                    end
                    else if (Length(DefaultExpression) > 0) and (DefaultExpression[1] = '''') then
                      asString := FastCopy(DefaultExpression, 2, Length(DefaultExpression) - 2)
                    else
                      asString := DefaultExpression;
                  end
                  else
                    asString := DefaultExpression;
              end;
            end;
        end;
      end;
    end;
  if UseGlobalContainer then
    GlobalContainer.DataSetEvent(Self, deOnNewRecord);
  if FContainer <> nil then
    FContainer.DataSetEvent(Self, deOnNewRecord);
  FDefaultsInited := True;
  inherited DoOnNewRecord
end;

function TFIBCustomDataSet.WillGenerateSQLs: Boolean;
begin
  with FAutoUpdateOptions do
    Result := UpdateOnlyModifiedFieldsInEffect and
      (KeyFields <> '') and (UpdateTableName <> '');
end;

// Size of a field in a saved dataset: it describes the column, not the buffer of the field
function StreamFieldSize(Field: TField): Integer;
begin
  if (Field is TFIBWideStringField) and (Field.FieldKind = fkData) then
    Result := TFIBWideStringField(Field).ServerSize
  else
    Result := Field.DataSize;
end;

procedure TFIBCustomDataSet.SaveToStream(Stream: TStream; SeekBegin: Boolean; AddInfo: AnsiString = '');
var
  i, fc, fs: Integer;
  Version: Integer;
begin
  FetchAll;
  with Stream do
  begin
    if SeekBegin then
      Seek(0, soFromBeginning);
    //

    WriteBuffer(StreamSignature[1], Length(StreamSignature));

    Version := StreamVersion;
    WriteBuffer(Version, SizeOf(Integer));
    //
    fc := Length(AddInfo);
    WriteBuffer(fc, SizeOf(Integer));
    if fc > 0 then
      WriteBuffer(AddInfo[1], fc);

    fc := CacheModelOptions.BufferChunks;
    WriteBuffer(fc, SizeOf(Integer));
    WriteBuffer(FRecordBufferSize, SizeOf(Integer));
    WriteBuffer(FCalcFieldsOffset, SizeOf(Integer));
    WriteBuffer(FBlockReadSize, SizeOf(Integer));
    WriteBuffer(FStringFieldCount, SizeOf(Integer));
    WriteBuffer(FRecordFieldCount, SizeOf(Integer));

    fc := FieldDefs.Count;
    WriteBuffer(fc, SizeOf(Integer));
    for i := 0 to Pred(fc) do
      with FieldDefs[i] do
      begin
        fs := Size;
        WriteBuffer(fs, SizeOf(Integer));
        WriteBuffer(DataType, SizeOf(TFieldType));

        fs := FieldNo;
        WriteBuffer(fs, SizeOf(Integer));
        WriteUTF8StrToStream(Name, Stream);
      end;

    FFieldDescrList.SaveToStream(Stream);

    fc := FieldCount;
    WriteBuffer(fc, SizeOf(Integer));
    for i := 0 to Pred(fc) do
    begin
      fs := StreamFieldSize(Fields[i]);
      WriteBuffer(fs, SizeOf(Integer));
      WriteBuffer(Fields[i].DataType, SizeOf(TFieldType));
    end;

    WriteBuffer(FRecordCount, SizeOf(Integer));
    WriteBuffer(FDeletedRecords, SizeOf(Integer));
    FRecordsCache.SaveToStream(Stream, False);
  end;
end;

procedure TFIBCustomDataSet.LoadFromStream(Stream: TStream; SeekBegin: Boolean);
var
  AddInfo: AnsiString;
begin
  LoadFromStream(Stream, SeekBegin, AddInfo)
end;

procedure TFIBCustomDataSet.LoadFromStream(Stream: TStream; SeekBegin: Boolean; var AddInfo: AnsiString);
var
  fc: Integer;
  i, fs: Integer;
  FieldNo, Version: Integer;
  ft: TFieldType;
  s: AnsiString;
  FieldDefSize: Integer;
  Name: string;
  UseDefaultFields: Boolean;
  procedure RaizeErrStream;
  begin
    raise Exception.Create(Format(SFIBErrorUnableStreamLoad, [CmpFullName(Self)]));
  end;

begin
  DisableControls;
  if not(csDesigning in ComponentState) then
    try
      Include(FRunState, drsInLoadFromStream);
      with Stream do
      begin
        if SeekBegin then
          Seek(0, soFromBeginning);
        SetString(s, nil, Length(StreamSignature));
        ReadBuffer(s[1], Length(StreamSignature));
        if s <> StreamSignature then
          raise Exception.Create('Can''t load dataset cache from Stream.');

        ReadBuffer(Version, SizeOf(Integer));
        if Version < 7 then
          raise Exception.Create
            ('Can''t load dataset cache from Stream.Incorrect version.');
        if Version > StreamVersion then
          FIBError(feFormatVersionNotSupported, [CmpFullName(Self) + '.LoadFromStream', Version, StreamVersion]);

        if Version >= 7 then
        begin
          ReadBuffer(fc, SizeOf(Integer));
          SetLength(AddInfo, fc);
          if fc > 0 then
            ReadBuffer(AddInfo[1], fc);

          if Active then
            Close;

          ReadBuffer(fc, SizeOf(Integer));
          CacheModelOptions.BufferChunks := fc;
          ReadBuffer(FRecordBufferSize, SizeOf(Integer));
          ReadBuffer(FCalcFieldsOffset, SizeOf(Integer));
          ReadBuffer(FBlockReadSize, SizeOf(Integer));
          ReadBuffer(FStringFieldCount, SizeOf(Integer));
          ReadBuffer(FRecordFieldCount, SizeOf(Integer));

          FieldDefs.BeginUpdate;
          FieldDefs.Clear;
          ReadBuffer(fc, SizeOf(Integer));
          for i := 0 to Pred(fc) do
          begin
            ReadBuffer(FieldDefSize, SizeOf(Integer));
            ReadBuffer(ft, SizeOf(TFieldType));
            ReadBuffer(FieldNo, SizeOf(Integer));
            // version 7 has the names in the system code page
            Name := ReadUTF8StrFromStream(Stream, Version >= 8);
            with TFieldDef.Create(FieldDefs, Name, ft, FieldDefSize, False, FieldNo) do
              InternalCalcField := False;
          end;

          FieldDefs.EndUpdate;
        end;

        FFieldDescrList.LoadFromStream(Stream, Version);
        ReadBuffer(fc, SizeOf(Integer));
        UseDefaultFields := False;
        if fc <> FieldCount then
        begin
          if (FieldCount = 0) and not Active then
          begin
            CreateFields;
            UseDefaultFields := True
          end;
          if fc <> FieldCount then
            RaizeErrStream;
        end;

        BindFields(True);
        for i := 0 to Pred(fc) do
        begin
          ReadBuffer(fs, SizeOf(Integer));
          if fs <> StreamFieldSize(Fields[i]) then
            RaizeErrStream;
          ReadBuffer(ft, SizeOf(TFieldType));
          if ft <> Fields[i].DataType then
            RaizeErrStream;
        end;
        try

          ReadBuffer(FRecordCount, SizeOf(Integer));
          ReadBuffer(FDeletedRecords, SizeOf(Integer));
          if not Assigned(FRecordsCache) then
          begin
            // the cached records hold the calculated fields as when the dataset is opened
            FCalcFieldsSavedCache := poCacheCalcFields in Options;
            if FCalcFieldsSavedCache then
              FRecordsCache := TFIBRecordsCache.Create(CacheModelOptions.BufferChunks,
                FRecordBufferSize, FBlockReadSize + CalcFieldsSize, FStringFieldCount)
            else
              FRecordsCache := TFIBRecordsCache.Create(CacheModelOptions.BufferChunks,
                FRecordBufferSize, FBlockReadSize, FStringFieldCount);
          end;

          FRecordsCache.LoadFromStream(Stream, False);
        except
          Close;
          raise;
        end;
        if not Active then
        begin
          Include(FRunState, drsInClone);
          try
            Open;
            if UseDefaultFields then
              SetHasDefaultFields(True);
            RefreshClientFields(False);
          finally
            Exclude(FRunState, drsInClone);
          end;
        end;
        // the stream holds the cached updates that ApplyUpdates writes
        FCountUpdatesPending := 0;
        if FCachedUpdates then
          CountCachedUpdates;
        // an apply that was not committed to the cache marks nothing after the load
        ClearAppliedMarks;
      end;
      First;
    finally
      Exclude(FRunState, drsInLoadFromStream);
      EnableControls
    end
end;

procedure TFIBCustomDataSet.SaveToFile(const FileName: string; AddInfo: AnsiString = '');
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(FileName, fmCreate);
  try
    SaveToStream(Stream, True, AddInfo);
  finally
    Stream.Free;
  end;
end;

procedure TFIBCustomDataSet.LoadFromFile(const FileName: string);
var
  AddInfo: AnsiString;
begin
  LoadFromFile(FileName, AddInfo);
end;

procedure TFIBCustomDataSet.LoadFromFile(const FileName: string; var AddInfo: AnsiString);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(FileName, fmOpenRead);
  try
    LoadFromStream(Stream, True, AddInfo);
    PrepareAdditionalInfo;
  finally
    Stream.Free;
  end;
end;

function TFIBCustomDataSet.RaiseLockError(LockError: TFIBLockStatus; ExceptMessage: string): TDataAction;
begin
  Result := daFail;
  if Assigned(FOnLockError) then
    FOnLockError(Self, LockError, ExceptMessage, Result);
  case Result of
    daFail: raise Exception.Create(ExceptMessage);
    daAbort: Abort
  end
end;

function TFIBCustomDataSet.ParamNameCount(const aParamName: string): Integer;
var
  i: Integer;
begin
  Result := 0;
  with Params do
  begin
    for i := Pred(Count) downto 0 do
      if Params[i].Name = aParamName then
        Inc(Result)
  end;
end;

function TFIBCustomDataSet.FindParam(const ParamName: string): TFIBXSQLVAR;
begin
  StartTransaction;
  Result := Params.ByName[ParamName];
end;

function TFIBCustomDataSet.ParamByName(const ParamName: string): TFIBXSQLVAR;
begin
  Result := Params.ByName[ParamName];
  if Result = nil then
    raise Exception.Create(Format(SFIBErrorParamNotExist, [ParamName, CmpFullName(Self)]));
end;

procedure TFIBCustomDataSet.ApplyUpdates;
begin
  ApplyUpdatesToDatabase(False);
end;

procedure TFIBCustomDataSet.ClearModifiedFlags(Kind: Byte; NeedRefreshFields: Boolean = True);
var
  i: Integer;
  Buff: TRecordBuffer;
begin
  // Commit Updates
  Buff := AllocRecordBuffer;
  try
    for i := 0 to Pred(FRecordCount) do
    begin
      ReadRecordCache(i, Buff, False);
      with PFIBRecordData(Buff)^ do
      begin
        case Kind of
          0:
            case TFIBCachedUpdateStatus(rdFlags and 7) of
              cusDeleted: rdFlags := Byte(cusDeletedApplied);
              cusInserted, cusModified: rdFlags := Byte(cusUnmodified);
            else
              Continue
            end;
          1:
            if (TFIBCachedUpdateStatus(rdFlags and 7) in [cusUnmodified, cusDeletedApplied]) then
              Continue
            else
              rdFlags := Byte(cusUnmodified);
        end;
        WriteRecordCache(i, Buff);
      end;
    end;
    FCountUpdatesPending := 0;
  finally
    FreeRecordBuffer(Buff);
  end;
  if (State = dsBrowse) and CachedUpdates then
    RefreshClientFields(NeedRefreshFields);
  // ^^^For refresh Grid buffer
  SaveOldBuffer(GetActiveBuf);
end;

procedure TFIBCustomDataSet.CloseProtect;
var
  i: Integer;
  Buff: PFIBRecordData;
begin
  if not Active then
    Exit;
  ClearModifiedFlags(1, False);
  // the TDataSet buffers keep the old status; no row may be read here (Delete with AutoCommit)
  for i := 0 to BufferCount - 1 do
  begin
    Buff := PFIBRecordData(Buffers[i]);
    if TFIBCachedUpdateStatus(Buff^.rdFlags and 7) = cusModified then
      Buff^.rdFlags := Byte(cusUnmodified);
  end;
end;

// The rows that ApplyUpdatesToDatabase wrote become applied; the rows it did not write stay pending
procedure TFIBCustomDataSet.CommitUpdatesToCache;
var
  i: Integer;
begin
  if FRecordsCache = nil then
    Exit;
  for i := 0 to Pred(FRecordCount) do
    if CachedFlags(i)^ and cfAppliedToDatabase <> 0 then
      SetCachedRowApplied(i);
  CountCachedUpdates;
  if (State = dsBrowse) and CachedUpdates then
    RefreshClientFields;
  SaveOldBuffer(GetActiveBuf);
end;

procedure TFIBCustomDataSet.ApplyUpdatesToDatabase(DontChangeCacheFlags: Boolean = True);
var
  i: Integer;
  Buff: TRecordBuffer;
  UpdateKind: TUpdateKind;
  cus: TFIBCachedUpdateStatus;
  RecordsInExecBlock: array of Integer;
  BlockErrorHandled: Boolean;
  UseSavepoints: Boolean;
  RunSavepoint, RowSavepoint: string;
  CurrentRow: Integer;

  // The row is in the database: its final status, or with DontChangeCacheFlags the mark for CommitUpdatesToCache
  procedure MarkApplied(RecNo: Integer);
  var
    Flags: PByte;
  begin
    if not DontChangeCacheFlags then
      SetCachedRowApplied(RecNo)
    else
    begin
      Flags := CachedFlags(RecNo);
      if TFIBCachedUpdateStatus(Flags^ and 7) in [cusModified, cusInserted, cusDeleted] then
        Flags^ := Flags^ or cfAppliedToDatabase;
    end;
  end;

  procedure MarkBlockApplied;
  var
    j: Integer;
  begin
    for j := 0 to Integer(High(RecordsInExecBlock)) do
      MarkApplied(RecordsInExecBlock[j]);
    RecordsInExecBlock := nil;
  end;

  // the records of a skipped block stay pending
  procedure ExecuteBlock;
  var
    SQL: WideString;
    Action: TFIBUpdateAction;
  begin
    FExecBlockStatement.Add('END');
    SQL := FExecBlockStatement.Text;
    FExecBlockStatement.Clear;
    Action := uaApply;
    while Action in [uaApply, uaRetry] do
      try
        UpdateTransaction.ExecSQLImmediate(SQL);
        Action := uaApplied;
      except
        on E: EFIBError do
        begin
          Action := uaFail;
          if Assigned(FOnUpdateError) then
            FOnUpdateError(Self, E, UpdateKind, Action);
          case Action of
            uaFail:
              begin
                BlockErrorHandled := True;
                raise;
              end;
            uaAbort: raise EAbort.Create(E.Message);
          end;
        end;
      end;
    if Action = uaApplied then
      MarkBlockApplied
    else
      RecordsInExecBlock := nil;
  end;

  procedure AddRecordToExecuteBlock(Kind: TFIBSQLKind);
  begin
    if not AddStatementToExecuteBlock(Kind) then
    begin
      ExecuteBlock;
      AddStatementToExecuteBlock(Kind);
    end;
    SetLength(RecordsInExecBlock, Length(RecordsInExecBlock) + 1);
    RecordsInExecBlock[High(RecordsInExecBlock)] := i;
  end;

  function SavepointsSupported: Boolean;
  begin
    Result := FCachedUpdates and (UpdateTransaction <> nil) and UpdateTransaction.InTransaction and
      (Database <> nil) and (UpdateTransaction.MainDatabase = Database) and Database.IsFirebirdConnect and
      (Database.ServerMajorVersion >= 2);
  end;

  function SavepointName(const Prefix: string): string;
  begin
    // OnUpdateRecord may apply the updates of another dataset in the same transaction
    Result := Prefix + IntToHex(NativeInt(Self), SizeOf(Pointer) * 2);
  end;

  // The row runs more than one statement: it can fail after a statement that changed data
  function RowCanFailHalfDone: Boolean;
  begin
    Result := not FAutoUpdateOptions.UseExecuteBlock and
      (Assigned(FOnUpdateRecord) or (UpdateObjectsList(UpdateKind).Count > 0) or
      ((UpdateKind = ukDelete) and (poRefreshAfterDelete in Options)));
  end;

  procedure StartRow;
  begin
    CurrentRow := i;
    // Under the run savepoint a row needs its own only when OnUpdateError can continue the run
    if UseSavepoints and RowCanFailHalfDone and ((RunSavepoint = '') or Assigned(FOnUpdateError)) then
    begin
      RowSavepoint := SavepointName('FIB_ROW_');
      UpdateTransaction.SetSavePoint(RowSavepoint);
    end;
  end;

  procedure RollBackRow;
  begin
    if RowSavepoint = '' then
      Exit;
    UpdateTransaction.RollBackToSavePoint(RowSavepoint);
    // Nothing of the row is in the database: it stays pending
    PFIBRecordData(Buff)^.rdFlags := Byte(cus);
    WriteRecordCache(CurrentRow, Buff);
  end;

  procedure FinishRow;
  var
    Savepoint: string;
  begin
    CurrentRow := -1;
    if RowSavepoint = '' then
      Exit;
    Savepoint := RowSavepoint;
    RowSavepoint := '';
    UpdateTransaction.ReleaseSavePoint(Savepoint);
  end;

  // The database and the cache flags agree afterwards; it raises nothing, the caller raises the error
  procedure UndoFailedRun;
  var
    RowUndone: Boolean;
  begin
    try
      if RunSavepoint <> '' then
      begin
        // DontChangeCacheFlags: nothing of the run stays in the database, no row is marked applied
        ClearAppliedMarks;
        UpdateTransaction.RollBackToSavePoint(RunSavepoint);
        UpdateTransaction.ReleaseSavePoint(RunSavepoint);
        if CurrentRow >= 0 then
        begin
          PFIBRecordData(Buff)^.rdFlags := Byte(cus);
          WriteRecordCache(CurrentRow, Buff);
        end;
      end
      else if not DontChangeCacheFlags then
      begin
        RowUndone := RowSavepoint <> '';
        RollBackRow;
        // The cache marks the rows before the failed one applied: they are committed
        if RowUndone or (CurrentRow < 0) or not RowCanFailHalfDone then
          AutoCommitUpdateTransaction;
      end;
    except
      // The error that stopped the run is raised
    end;
    RowSavepoint := '';
  end;

  // The dataset statements; without UseExecuteBlock they leave the final status in the cache
  procedure RunStatements;
  begin
    case cus of
      cusModified:
        if CanEdit then
          if FAutoUpdateOptions.UseExecuteBlock then
            AddRecordToExecuteBlock(skModify)
          else
          begin
            AutoGenerateSQLText(dsEdit);
            InternalPostRecord(FQUpdate, Buff);
          end;
      cusInserted:
        if CanInsert then
          if FAutoUpdateOptions.UseExecuteBlock then
            AddRecordToExecuteBlock(FIBDataSet.skInsert)
          else
          begin
            AutoGenerateSQLText(dsInsert);
            InternalPostRecord(FQInsert, Buff);
          end;
      cusDeleted:
        if CanDelete then
          if FAutoUpdateOptions.UseExecuteBlock then
            AddRecordToExecuteBlock(FIBDataSet.skDelete)
          else
            InternalDeleteRecord(FQDelete, Buff);
    end;
    // a row left pending was not written (No Action, a deleted row that RefreshSQL still returns)
    if DontChangeCacheFlags and not FAutoUpdateOptions.UseExecuteBlock and
      not (CachedStatus(i) in [cusModified, cusInserted, cusDeleted]) then
    begin
      CachedFlags(i)^ := Byte(cus);
      MarkApplied(i);
    end;
  end;

  // Ends with uaApplied or uaSkip; uaFail and uaAbort raise
  procedure ApplyRow;
  var
    Action: TFIBUpdateAction;
    Applied, ResumeApply: Boolean;
  begin
    Action := uaRetry;
    Applied := False;
    repeat
      try
        FTypeDispositionField := dfRRecNumber;
        FInspectRecNo := i;
        if Action = uaRetry then
        begin
          Action := uaApply;
          if Assigned(FOnUpdateRecord) then
            repeat
              Action := uaFail;
              FOnUpdateRecord(Self, UpdateKind, Action);
            until Action <> uaRetry;
        end;
        case Action of
          uaApply:
            begin
              RunStatements;
              FinishRow;
              Applied := True;
              Action := uaApplied;
              if Assigned(FAfterUpdateRecord) then
              begin
                ResumeApply := True;
                FAfterUpdateRecord(Self, UpdateKind, ResumeApply);
                if not ResumeApply then
                  Abort;
              end;
            end;
          uaApplied: MarkApplied(i);
          uaFail: FIBError(feUpdateRecordNotApplied, [CmpFullName(Self)]);
          uaAbort: Abort;
        end;
      except
        on E: EFIBError do
        begin
          // a failed block was already reported to OnUpdateError
          if BlockErrorHandled then
            raise;
          RollBackRow;
          Action := uaFail;
          if Assigned(FOnUpdateError) then
            FOnUpdateError(Self, E, UpdateKind, Action);
          case Action of
            uaFail: raise;
            uaAbort: raise EAbort.Create(E.Message);
          end;
          // AfterUpdateRecord raised: the row is in the database
          if Applied then
            Action := uaApplied
          else if Action = uaApplied then
            MarkApplied(i);
        end;
      end;
    until Action in [uaApplied, uaSkip];
  end;

begin
  if State in [dsEdit, dsInsert] then
    Post;
  if FRecordCount = 0 then
    Exit;
  AutoStartUpdateTransaction;
  UseSavepoints := SavepointsSupported;
  RunSavepoint := '';
  RowSavepoint := '';
  CurrentRow := -1;
  BlockErrorHandled := False;
  // the marks of a run that was not committed to the cache
  ClearAppliedMarks;
  Buff := AllocRecordBuffer;
  try
    // Without changing the cache flags a failed run leaves nothing in the database
    if UseSavepoints and DontChangeCacheFlags then
    begin
      RunSavepoint := SavepointName('FIB_RUN_');
      UpdateTransaction.SetSavePoint(RunSavepoint);
    end;
    try
      for i := 0 to Pred(FRecordCount) do
      begin
        cus := CachedStatus(i);
        case cus of
          cusModified: UpdateKind := ukModify;
          cusInserted: UpdateKind := ukInsert;
          cusDeleted: UpdateKind := ukDelete;
        else
          Continue
        end;
        ReadRecordCache(i, Buff, False);
        StartRow;
        ApplyRow;
        FinishRow;
      end;
      FTypeDispositionField := dfNormal;

      // more than the EXECUTE BLOCK line: records without changes add no statement
      if FAutoUpdateOptions.UseExecuteBlock and (FExecBlockStatement <> nil) then
        if FExecBlockStatement.Count > 1 then
          ExecuteBlock
        else
        begin
          FExecBlockStatement.Clear;
          MarkBlockApplied;
        end;
    except
      UndoFailedRun;
      CountCachedUpdates;
      raise;
    end;
    // with DontChangeCacheFlags the applied rows stay pending until CommitUpdatesToCache
    CountCachedUpdates;
    // Skipped records stay cached, the applied ones are committed
    if FAutoCommit then
      AutoCommitUpdateTransaction
    else if RunSavepoint <> '' then
      UpdateTransaction.ReleaseSavePoint(RunSavepoint);

  finally
    if Assigned(FExecBlockStatement) then
      FExecBlockStatement.Clear;
    FreeRecordBuffer(Buff);
    FTypeDispositionField := dfNormal;
    RefreshClientFields
  end;
end;

function TFIBCustomDataSet.RecordStatus(RecNumber: Integer): TUpdateStatus;
var
  Buff: TRecordBuffer;
begin
  Buff := AllocRecordBuffer;
  try
    ReadRecordCache(RecNumber, Buff, False);
    with PFIBRecordData(Buff)^ do
      if not(TFIBCachedUpdateStatus(rdFlags and 7) in [cusUnInserted, cusDeletedApplied]) then
        Result := TUpdateStatus(rdFlags and 7)
      else
        Result := usDeleted;
  finally
    FreeRecordBuffer(Buff);
  end
end;

procedure TFIBCustomDataSet.UpdateFieldsProps;
var
  i: Integer;
  Scale: Short;
  AliasFieldInfo, FieldInfo: TFIBFieldInfo;
  RelTable, RelField: string;
  ModifiedTable: string;
  ModifiedTableAlias: string;
begin
  if drsInClone in FRunState then
    Exit;

  if AutoUpdateOptions.AutoReWriteSqls then
  begin
    ModifiedTable := FAutoUpdateOptions.ModifiedTableName;
    ModifiedTableAlias := FAutoUpdateOptions.AliasModifiedTable
  end
  else
  begin
    if EmptyStrings(QUpdate.SQL) then
      ModifiedTable := QInsert.ModifyTable
    else
      ModifiedTable := QUpdate.ModifyTable;
    ModifiedTableAlias := '';
  end;
  for i := 0 to Pred(FieldCount) do
  begin
    if poAutoFormatFields in FOptions then
    begin
      // Format Fields routine
      case Fields[i].DataType of
        ftDate:
          with TDateField(Fields[i]) do
          begin
            if DisplayFormat = '' then
              DisplayFormat := FDefaultFormats.DisplayFormatDate;
          end;
        ftTime:
          with TTimeField(Fields[i]) do
          begin
            if DisplayFormat = '' then
              DisplayFormat := FDefaultFormats.DisplayFormatTime;
          end;
        ftDateTime:
          with TDateTimeField(Fields[i]) do
          begin
            if DisplayFormat = '' then
              DisplayFormat := FDefaultFormats.DateTimeDisplayFormat;
          end;
        ftSmallint, ftInteger, ftFloat:
          with TNumericField(Fields[i]) do
          begin
            Scale := GetFieldScale(TNumericField(Fields[i]));

            if Scale < 0 then
            begin
              if DisplayFormat = '' then
                DisplayFormat := UseFormat(FDefaultFormats.NumericDisplayFormat, -Scale);
              if EditFormat = '' then
                EditFormat := UseFormat(FDefaultFormats.NumericEditFormat, -Scale)
            end;
          end;
        ftBCD:
          with TBCDField(Fields[i]) do
            if (Size > 0) and not Currency then
            begin
              if DisplayFormat = '' then
                DisplayFormat := UseFormat(FDefaultFormats.NumericDisplayFormat, Size);
              if EditFormat = '' then
                EditFormat := UseFormat(FDefaultFormats.NumericEditFormat, Size);
            end;
      end;
    end; // end Format

    if (PrepareOptions * [pfSetRequiredFields, pfSetReadOnlyFields, pfImportDefaultValues, psUseBooleanField] <> []) or
      ((psApplyRepositary in PrepareOptions) and (urFieldsInfo in Database.UseRepositories)) or
      (Fields[i] is TFIBMemoField) and (psSupportUnicodeBlobs in PrepareOptions) then
    begin
      RelTable := 'ALIAS';
      RelField := Fields[i].FieldName;
      AliasFieldInfo := TableInfoCache.GetFieldInfo(Database, RelTable, RelField, (psApplyRepositary in PrepareOptions) and
        (urFieldsInfo in Database.UseRepositories));

      RelTable := GetRelationTableName(Fields[i]);
      RelField := GetRelationFieldName(Fields[i]);

      if not Fields[i].ReadOnly and (pfSetReadOnlyFields in PrepareOptions) and (Fields[i].FieldKind = fkData) then
      begin
        if AutoUpdateOptions.AutoReWriteSqls then
        begin
          RelTable := FormatIdentifier(Database.SQLDialect, RelTable);
          // Both are formatted identifiers: a quoted name is case sensitive
          Fields[i].ReadOnly := RelTable <> ModifiedTable;
          if not Fields[i].ReadOnly and AutoUpdateOptions.ModifiedTableHaveAlias then
          begin
            Fields[i].ReadOnly := not IsEqualSQLNames
              (FormatIdentifier(3, TableAliasForField(Fields[i].FieldName)), ModifiedTableAlias);
          end;
        end
        else if not CachedUpdates or not Assigned(OnUpdateRecord) then
          Fields[i].ReadOnly := (RelTable <> ModifiedTable);
      end;
      if ((RelField = '') or (RelTable = '')) and (AliasFieldInfo = nil) then
        Continue;
      FieldInfo := TableInfoCache.GetFieldInfo(Database, RelTable, RelField, (psApplyRepositary in PrepareOptions) and
        (urFieldsInfo in Database.UseRepositories));
      if (FieldInfo = nil) then
        FieldInfo := AliasFieldInfo;
      if (FieldInfo = nil) then
        Continue;
      if (Fields[i] is TFIBMemoField) and ((psSupportUnicodeBlobs in PrepareOptions) or Database.NeedUTFEncodeDDL) then
        TFIBMemoField(Fields[i]).InternalSetCharSet(FieldInfo.CharSetID);

{$IFDEF C24}with FormatSettings do {$ENDIF}
        if pfImportDefaultValues in PrepareOptions then
          if (Fields[i] is TNumericField) then
          begin
            // Be sure to handle '1.0' with different DecSep!
            if (DecimalSeparator <> '.') then
              Fields[i].DefaultExpression := ReplaceStr(FieldInfo.DefaultValue, '.', DecimalSeparator)
            else if IsNumericStr(FieldInfo.DefaultValue) then
              Fields[i].DefaultExpression := FieldInfo.DefaultValue;
          end
          else if (Fields[i] is TDateTimeField) and not StringIsDateTimeDefValue
            (FastUpperCase(FastTrim(FieldInfo.DefaultValue))) then
          begin
            with Fields[i] do
              case DataType of
                ftDate: DefaultExpression := ToClientDateFmt(FieldInfo.DefaultValue, 1);
                ftTime: DefaultExpression := ToClientDateFmt(FieldInfo.DefaultValue, 2);
              else
                DefaultExpression := ToClientDateFmt(FieldInfo.DefaultValue, 0)
              end
          end
          else
          begin
            if (Fields[i] is TFIBBooleanField) then
            begin
              if FieldInfo.DefaultValue = '1' then
                Fields[i].DefaultExpression := TFIBBooleanField(Fields[i]).StringTrue
              else if FieldInfo.DefaultValue = '0' then
                Fields[i].DefaultExpression := TFIBBooleanField(Fields[i]).StringFalse;
            end
            else if (Fields[i] is TDateTimeField) then
              Fields[i].DefaultExpression := FastTrim(FieldInfo.DefaultValue)
            else if Fields[i] is TFIBStringField then
            begin
              TFIBStringField(Fields[i]).DefaultValueEmptyString := FieldInfo.DefaultValueEmptyString;
              if Length(FieldInfo.DefaultValue) > 0 then
                Fields[i].DefaultExpression := '''' + FieldInfo.DefaultValue + '''';
            end
            else
              Fields[i].DefaultExpression := FieldInfo.DefaultValue;
          end;

      if (AliasFieldInfo <> nil) then
        FieldInfo := AliasFieldInfo;

      if (Fields[i].FieldKind = fkData) then
      begin
        if not Fields[i].ReadOnly and not(psCanEditComputedFields in PrepareOptions) and
          (pfSetReadOnlyFields in PrepareOptions) then
        begin
          Fields[i].ReadOnly := FieldInfo.IsComputed;
        end;

        if (pfSetRequiredFields in PrepareOptions) then
          Fields[i].Required := not QSelect[Fields[i].FieldName].ServerNullable and
            IsBlank(FieldInfo.DefaultValue) and not FieldInfo.IsTriggered;
      end;

      if psApplyRepositary in PrepareOptions then
      begin
        // Info from FIB$FIELDS_INFO
        if FieldInfo.WithAdditionalInfo then
        begin
          if FieldInfo.DisplayWidth <> 0 then
            Fields[i].DisplayWidth := FieldInfo.DisplayWidth;
          if FieldInfo.DisplayLabel <> '' then
            Fields[i].DisplayLabel := FieldInfo.DisplayLabel;
          Fields[i].Visible := FieldInfo.Visible;
          if (FieldInfo.DisplayFormat <> '') then
            if (Fields[i] is TNumericField) then
              TNumericField(Fields[i]).DisplayFormat := FieldInfo.DisplayFormat
            else if (Fields[i] is TDateTimeField) then
              TDateTimeField(Fields[i]).DisplayFormat := FieldInfo.DisplayFormat;
          if (FieldInfo.EditFormat <> '') then
            if (Fields[i] is TNumericField) then
              TNumericField(Fields[i]).EditFormat := FieldInfo.EditFormat;
        end;

        if UseGlobalContainer then
          GlobalContainer.DoOnApplyFieldRepository(Self, Fields[i], FieldInfo);
        if Assigned(FContainer) then
          FContainer.DoOnApplyFieldRepository(Self, Fields[i], FieldInfo);

        if Assigned(FOnApplyFieldRepository) then
          FOnApplyFieldRepository(Self, Fields[i], FieldInfo);
      end;
    end;
  end;
end;

// Filter works

procedure TFIBCustomDataSet.AddedFilterRecord(DataSet: TDataSet; var Accept: Boolean);
begin
  // abstract method
end;

function TFIBCustomDataSet.RecordCountFromSrv: Integer;
var
  i: Integer;
  s: string;
begin
  Result := 0;
  if (QSelect.Transaction = nil) or (not QSelect.Transaction.Active) then
    Exit;
  with FRecordCountQuery do
    try
      Close;
      if QSelect.Database <> Database then
        Database := QSelect.Database;
      if QSelect.Transaction <> Transaction then
        Transaction := QSelect.Transaction;
      s := '';
      if Assigned(FOnAskRecordCount) then
        FOnAskRecordCount(TFIBDataSet(Self), s);
      if s = '' then
        if Database.IsFirebirdConnect and (Database.ServerMajorVersion >= 2) then
          begin
            // a derived table needs a distinct name for every column; Prepare would close an open cursor
            if not QSelect.Open then
              QSelect.Prepare;
            s := '';
            for i := 1 to QSelect.FieldCount do
              s := s + ',C' + IntToStr(i);
            // the line breaks end a "--" comment of SelectSQL
            s := 'Select Count(*) from (' + #13#10 + QSelect.ReadySQLText(False) + #13#10 + ') COUNTED_ROWS(' +
              FastCopy(s, 2, MaxInt) + ')';
          end
        else
          s := CountSelect(QSelect.ReadySQLText(False));
      if (s + #13#10) <> SQL.Text then
        SQL.Text := s;
      if SQL.Text = '' then
        Exit;
      for i := 0 to Pred(Params.Count) do
        Params[i].Value := QSelect.Params.ByName[Params[i].Name].Value;
      Prepare;
      for i := 0 to Pred(OnlySrvParams.Count) do
        Params.ByName[OnlySrvParams[i]].Value := QSelect.Params.ByName
          [OnlySrvParams[i]].Value;
      try
        ExecQuery;
        if Eof then
          Result := 0
        else
          Result := Fields[0].asInteger;
        FRecordCountQuery.FreeHandle;
      except
        on E: Exception do
          raise Exception.Create(Format(SFIBErrorUnableGetRecordCount, [CmpFullName(Self)]) + #13#10 + E.Message);
      end;
    finally
    end
end;

function TFIBCustomDataSet.GetFieldForTable(const Relation: string): TField;
var
  i: Integer;
  q: string;
begin
  Result := nil;
  if Length(Relation) = 0 then
    Exit;
  if Relation[1] = '"' then
    q := '"'
  else
    q := '';
  for i := 0 to Pred(FieldCount) do
    if (q + GetRelationTableName(Fields[i]) + q = Relation) then
    begin
      Result := Fields[i];
      Exit;
    end;
end;

function TFIBCustomDataSet.LockRecord(RaiseErr: Boolean = True): TFIBLockStatus;
var
  ExceptMessage: string;
  Retry: Boolean;
  tf: TField;
  i: Integer;
  UnknownErrorMsg, LockTxt: string;
  TableName: string;
  Where: string;
begin
  LockTxt := '';
  if Assigned(FOnLockSQLText) then
  begin
    FOnLockSQLText(TFIBDataSet(Self), LockTxt)
  end;

  if LockTxt = '' then
  begin
    if (EmptyStrings(QUpdate.SQL) or (AutoUpdateOptions.AutoReWriteSqls and
      AutoUpdateOptions.UpdateOnlyModifiedFieldsInEffect)) then
      with AutoUpdateOptions do
        if AutoReWriteSqls then
        begin
          LockTxt := UpdateTableName;
          if KeyFieldList.Count > 0 then
          begin
            Where := KeyFieldList[0] + '=?' + KeyFieldList[0];
            for i := 1 to KeyFieldList.Count - 1 do
              Where := Where + ' and ' + KeyFieldList[i] + '=?' + KeyFieldList[i];
          end
          else
            raise Exception.Create(SFIBErrorUnableLock)
        end
        else
          raise Exception.Create(SFIBErrorUnableLock)
    else
    begin
      LockTxt := GetModifyTable(QUpdate.ReadySQLText(False), True);
      Where := QUpdate.WhereClause[1]
    end;
    if (LockTxt <> '') then
    begin
      TableName := ExtractWord(1, LockTxt, CharsAfterClause);
      if poUseSelectForLock in Options then
      begin
        LockTxt := 'SELECT 0 FROM ' + LockTxt + ' WHERE ' + Where + ' FOR UPDATE WITH LOCK';
      end
      else
      begin
        tf := GetFieldForTable(TableName);
        if tf <> nil then
        begin
          LockTxt := 'UPDATE ' + LockTxt + ' SET ' +
            FormatIdentifier(Database.SQLDialect, GetRelationFieldName(tf)) +
            '= ?' + FormatIdentifier(Database.SQLDialect, tf.FieldName) +
            ' WHERE ' + Where;
        end
        else
          LockTxt := ''
      end;
    end;
  end;
  if LockTxt <> '' then
  begin
    if (FLockQuery.SQL.Count = 0) or (FLockQuery.SQL.Text <> LockTxt + #13#10) then
      FLockQuery.SQL.Text := LockTxt
  end
  else
    FLockQuery.SQL.Assign(QUpdate.SQL);
  if FLockQuery.Database <> Database then
    FLockQuery.Database := Database;
  if FLockQuery.Transaction <> UpdateTransaction then
    FLockQuery.Transaction := UpdateTransaction;

  if not CachedUpdates and not(State in [dsEdit, dsInsert]) then
    SaveOldBuffer(GetActiveBuf);
  SetQueryParams(FLockQuery, GetActiveBuf);
  if CachedUpdates then
    for i := 0 to Pred(FLockQuery.Params.Count) do
    begin
      tf := FindField(FLockQuery.Params[i].Name);
      if (tf <> nil) and not tf.IsBlob then
        if tf.isNull then
          FLockQuery.Params[i].isNull := True
        else if tf is TDateTimeField then
          FLockQuery.Params[i].asDateTime := tf.OldValue
        else
          FLockQuery.Params[i].Value := tf.OldValue
    end;
  Result := lsUnknownError;
  Retry := True;
  while Retry do
  begin
    try
      if (not UpdateTransaction.InTransaction) and (poStartTransaction in Options) then
        UpdateTransaction.StartTransaction;
      FLockQuery.ExecQuery;
      if FLockQuery.RowsAffected = 1 then
        Result := lsSuccess
      else if FLockQuery.RowsAffected = 0 then
        Result := lsNotExist
      else
        Result := lsMultiply;
    except
      on E: EFIBError do
        case E.SQLCode of
          sqlcode_deadlock: Result := lsDeadLock;
          sqlcode_901:
            if E.IBErrorCode = isc_lock_conflict then
              Result := lsDeadLock
            else
            begin
              UnknownErrorMsg := E.Message;
              Result := lsUnknownError
            end;
        else
          UnknownErrorMsg := E.Message;
          Result := lsUnknownError
        end;
    end;
    if (Result <> lsSuccess) and RaiseErr then
    begin
      case Result of
        lsDeadLock: ExceptMessage := SEdDeadLockMess;
        lsNotExist: ExceptMessage := SEdNotExistRecord;
        lsMultiply: ExceptMessage := SEdMultiplyRecord;
        lsUnknownError: ExceptMessage := UnknownErrorMsg;
      end;
      ExceptMessage := SEdErrorPrefix + ExceptMessage;
      Retry := RaiseLockError(Result, ExceptMessage) = daRetry
    end
    else
      Retry := False
  end;
end;
//

// other routine stuff

procedure TFIBCustomDataSet.OpenWP(const ParamValues: array of Variant);
begin
  if High(ParamValues) > -1 then
    FQSelect.SetParamValues(ParamValues);
  Open
end;

procedure TFIBCustomDataSet.OpenWP(const ParamNames: string; const ParamValues: array of Variant);
begin
  FQSelect.SetParamValues(ParamNames, ParamValues);
  Open
end;

procedure TFIBCustomDataSet.OpenWPS(const ParamSources: array of IFIBParamSource);
begin
  AssignSQLObjectParams(Self, ParamSources);
  Open;
end;

procedure TFIBCustomDataSet.ReOpenWP(const ParamValues: array of Variant);
begin
  Close;
  OpenWP(ParamValues)
end;

procedure TFIBCustomDataSet.ReOpenWP(const ParamNames: string; const ParamValues: array of Variant);
begin
  Close;
  OpenWP(ParamNames, ParamValues)
end;

procedure TFIBCustomDataSet.ReOpenWPS(const ParamSources: array of IFIBParamSource);
begin
  Close;
  OpenWPS(ParamSources)
end;

procedure TFIBCustomDataSet.BatchRecordToQuery(ToQuery: TFIBQuery);
begin
  AssignSQLObjectParams(ToQuery, [Self]);
  ToQuery.ExecQuery;
end;

procedure TFIBCustomDataSet.BatchAllRecordsToQuery(ToQuery: TFIBQuery);
var
  OldBookMark: TBookmark;
begin
  OldBookMark := BookMark;
  DisableControls;
  DisableScrollEvents;
  try
    First;
    while not Eof do
    begin
      BatchRecordToQuery(ToQuery);
      Next;
    end;
  finally
    BookMark := OldBookMark;
    EnableControls;
    EnableScrollEvents;
  end;
end;

// Clone Records routine

function FieldInArray(Field: TField; Arr: array of const): Boolean;
var
  i: NativeInt;
  CI: Boolean;
begin
  CI := True;
  if Field.DataSet is TFIBCustomDataSet then
    if (TFIBCustomDataSet(Field.DataSet).Database <> nil) then
      with TFIBCustomDataSet(Field.DataSet).Database do
      begin
        CI := (SQLDialect < 3) or (UpperOldNames)
      end;
  Result := False;
  for i := Low(Arr) to High(Arr) do
    with Arr[i] do
    begin
      case VType of
        vtInteger: Result := Field.Index = VInteger;
        vtPChar: Result := EqualNames(CI, Field.FieldName, string(vPChar));
        vtAnsiString: Result := EqualNames(CI, Field.FieldName, string(VAnsiString));
        vtPointer:
          if TObject(VPointer) is TStrings then
            if CI then
              Result := TStrings(VPointer).IndexOf(AnsiUpperCase(Field.FieldName)) <> -1
            else
              Result := TStrings(VPointer).IndexOf(Field.FieldName) <> -1
          else if TObject(VPointer) is TField then
            Result := VPointer = Field;
        vtObject:
          if VObject is TStrings then
            if CI then
              Result := TStrings(VObject).IndexOf(AnsiUpperCase(Field.FieldName)) <> -1
            else
              Result := TStrings(VObject).IndexOf(Field.FieldName) <> -1
          else if VObject is TField then
            Result := VObject = Field;
        vtUnicodeString: Result := EqualNames(CI, Field.FieldName, string(VString));
      end;
      if Result then
        Exit
    end;
end;

procedure TFIBCustomDataSet.CloneRecord(SrcRecord: Integer; IgnoreFields: array of const);
var
  i, R: Integer;
  ForceInsert: Boolean;
begin
  if State = dsInsert then
    R := FRecordCount + 1
  else
    R := FRecordCount;
  if (SrcRecord > R) or (SrcRecord < 1) then
    Exit;
  ForceInsert := State <> dsInsert;
  if ForceInsert then
    Insert;
  for i := 0 to Pred(FieldCount) do
    if (Fields[i].FieldKind in [fkData]) and not FieldInArray(Fields[i], IgnoreFields) then
    begin
      Fields[i].Value := RecordFieldValue(Fields[i], SrcRecord);
    end;
end;

procedure TFIBCustomDataSet.CloneCurRecord(IgnoreFields: array of const);
begin
  CloneRecord(GetRealRecno, IgnoreFields)
end;

// Wrappers

function TFIBCustomDataSet.FieldByFieldNo(FieldNo: Integer): TField;
begin
  Result := FieldByNumber(FieldNo);
end;

// Containers stuff

procedure TFIBCustomDataSet.SetContainer(Value: TDataSetsContainer);
begin
  if FContainer <> Value then
  begin
    if FContainer <> nil then
      FContainer.RemoveDataSet(Self);
    FContainer := Value;
    if FContainer <> nil then
    begin
      FContainer.FreeNotification(Self);
      FContainer.AddDataSet(Self);
    end;
  end;
end;

procedure TFIBCustomDataSet.Notification(AComponent: TComponent; Operation: TOperation);
var
  i: Integer;
begin
  inherited Notification(AComponent, Operation);
  case Operation of
    opRemove:
      if (AComponent = FContainer) then
        FContainer := nil
      else if (AComponent is TField) and not(csDestroying in ComponentState) then
      begin
        i := FFNFields.IndexOfObject(AComponent);
        if i <> -1 then
          FFNFields.Delete(i);
      end;
  end;
end;

function TFIBCustomDataSet.AddStatementToExecuteBlock(SK: TFIBSQLKind): Boolean;
var
  s: string;
  Size: Integer;
begin
  if not Assigned(FExecBlockStatement) then
    FExecBlockStatement := TStringList.Create;
  if FExecBlockStatement.Count = 0 then
  begin
    FBlockContextCount := 0;
    FExecBlockStatement.Add('EXECUTE BLOCK AS BEGIN');
    FBlockSize := Length(FExecBlockStatement[0]) + 2;
  end;
  with FAutoUpdateOptions do
    s := GenerateSQLTextNoParams(UpdateTableName, KeyFields, SK);
  // a record posted without changes with UpdateOnlyModifiedFields
  Result := s = '';
  if Result then
    Exit;
  s := s + ';';

  // the limit is in bytes of the text sent to the server
  Size := Length(EncodeSQLText(s, Database.Capabilities.CodePage));
  // each line ends with CRLF, 5 for the last line 'END'
  Result := (FBlockContextCount < 255) and (FBlockSize + Size + 2 <= High(Word) - 5);
  if Result then
  begin
    FExecBlockStatement.Add(s);
    Inc(FBlockSize, Size + 2);
    Inc(FBlockContextCount);
  end
  else if FBlockContextCount = 0 then
    raise Exception.Create(Format(SFIBErrorExecuteBlockRowSize, [CmpFullName(Self), Size]));
end;

procedure TFIBCustomDataSet.AutoGenerateSQLText(ForState: TDataSetState);
var
  s: string;
  tmp: TFIBIncludeFieldsToSQL;
begin
  with FAutoUpdateOptions do
    if UpdateOnlyModifiedFieldsInEffect and (KeyFields <> '') and (UpdateTableName <> '') then
    begin
      if SeparateBlobUpdate then
        tmp := ifsNoBlob
      else
        tmp := ifsAllFields;
      case ForState of
        dsEdit:
          begin
            s := GenerateSQLText(UpdateTableName, KeyFields, skModify, tmp, UseReturningFields);
            // TStrings.Text ends with a line break
            if s <> TrimRight(UpdateSQL.Text) then
              UpdateSQL.Text := s;
          end;
        dsInsert:
          begin
            s := GenerateSQLText(UpdateTableName, KeyFields, FIBDataSet.skInsert, tmp, UseReturningFields);
            if s <> TrimRight(InsertSQL.Text) then
              InsertSQL.Text := s;
          end;
      end;
    end;
  GenerateUpdateBlobsSQL;
end;

function TFIBCustomDataSet.GenerateSQLTextNoParams(const TableName, KeyFieldNames: string; SK: TFIBSQLKind): string;
const
  Indent = ' ';
var
  i: Integer;
  pWhereClause, InsValuesStr: string;
  AcceptCount: Integer;
  RealKeyFieldName, RealFieldName: string;
  FieldTableName: string;
  FieldTableAlias: string;
  KeyFieldList: TList;
  KeyIndex: TFIBListIndex;
  FormatTableName: string;
  RelTableName: string;
  TableInfo: TFIBTableInfo;
  FieldInfo: TFIBFieldInfo;
  DataFieldName: string;
  AliasTableName: string;
  fc: Integer;
  OldForceIsNull: Boolean;
  CanNtIncToWhere: Boolean;
  SQLTxt: string;
  MatchingStr: string;

  procedure GetFieldList(List: TList; const FieldNames: string);
  var
    Pos: Integer;
    Field: TField;
  begin
    Pos := 1;
    while Pos <= Length(FieldNames) do
    begin
      Field := FN(ExtractFieldName(FieldNames, Pos));
      if Field <> nil then
        List.Add(Field);
    end;
  end;

  // Unicode text, encoded by ExecSQLImmediate. NONE: SQL text in the system code page, text of
  // another one as bytes with an introducer (hex literals: Firebird 2.5+)
  function TextLiteral(Field: TField; const S: string): string;
  var
    CharSetID: Integer;
    CodePage: Word;
    CharSetName: string;
    Bytes: FIBByteString;
  begin
    if (S <> '') and (Database.Capabilities.AttachmentCharSetID = 0) and Database.IsFirebirdConnect and
      ((Database.ServerMajorVersion > 2) or (Database.ServerMajorVersion = 2) and (Database.ServerMinorVersion >= 5)) then
    begin
      if Field.IsBlob then
      begin
        CharSetID := BlobFieldCharSetID(Field);
        CodePage := BlobFieldCodePage(Field);
      end
      else
      begin
        CharSetID := StringFieldCharSetID(Field);
        CodePage := StringFieldCodePage(Field);
      end;
      if (CharSetID >= 0) and not IsSystemCodePage(CodePage) then
      begin
        CharSetName := FirebirdCharSetName(CharSetID);
        if CharSetName <> '' then
        begin
          Bytes := EncodeFieldValue(Field, S, CodePage);
          Exit('_' + CharSetName + ' ' + SQLHexLiteral(Pointer(Bytes)^, Length(Bytes)));
        end;
      end;
    end;
    Result := SQLStringLiteral(S);
  end;

  function FieldValueToStr(Field: TField; Old: Boolean): string;
  var
    v: Variant;
    SQLType: Integer;
    ZoneName: string;
  begin
    if Old then
      v := Field.OldValue
    else
      v := Field.Value;
    if VarIsNull(v) or VarIsEmpty(v) then
    begin
      Result := 'NULL';
      Exit;
    end;
    case Field.DataType of
      ftBoolean:
        begin
          // an emulated boolean is a SMALLINT column, a BOOLEAN column does not accept 0/1
          SQLType := FieldSQLType(Field);
          if (SQLType <> 0) and (SQLType <> SQL_BOOLEAN) and (SQLType <> IB_SQL_BOOLEAN) then
            Result := IntToStr(Ord(Boolean(v)))
          else if Boolean(v) then
            Result := 'TRUE'
          else
            Result := 'FALSE';
        end;
      ftBlob, ftBytes:
        raise Exception.Create(Format(SFIBErrorExecuteBlockField, [CmpFullName(Self), Field.FieldName]));
      ftTime, ftDateTime:
        begin
          Result := SqlTxtRtns.FieldValueToStr(Field, Old);
          // WITH TIME ZONE: the local time of the value in its own zone
          ZoneName := TimeZoneFieldLiteralZone(Field, Old);
          if ZoneName <> '' then
            System.Insert(' ' + ZoneName, Result, Length(Result));
        end;
      ftString, ftWideString, ftMemo, ftWideMemo, ftFmtMemo:
        Result := TextLiteral(Field, VarToStr(v));
    else
      Result := SqlTxtRtns.FieldValueToStr(Field, Old);
    end;
  end;

begin
  Result := '';
  if (TableName = '') or (FieldCount = 0) then
    raise Exception.Create(Format(SFIBErrorGenerationError, [CmpFullName(Self), SQLKindNames[SK], TableName]));

  if FAutoUpdateOptions.UpdateTableName = TableName then
  begin
    FormatTableName := FAutoUpdateOptions.ModifiedTableName;
    AliasTableName := FAutoUpdateOptions.AliasModifiedTable;
  end
  else
  begin
    with Database do
      if PosAlias(TableName) = 0 then
      begin
        FormatTableName := EasyFormatIdentifier(SQLDialect, TableName, EasyFormatsStr);
        AliasTableName := FormatTableName;
      end
      else
      begin
        FormatTableName := EasyFormatIdentifier(SQLDialect, CutTableName(TableName), EasyFormatsStr);
        AliasTableName := NormalizeIdentifier(SQLDialect, CutAlias(TableName));
      end;
  end;

  TableInfo := TableInfoCache.GetTableInfo(Database, FormatTableName, False);
  if TableInfo = nil then
    raise Exception.Create(Format(SFIBErrorGenerationError, [CmpFullName(Self), SQLKindNames[SK], TableName]));

  begin // begin create added where condition
    KeyFieldList := TList.Create;
    try
      GetFieldList(KeyFieldList, KeyFieldNames);

      // Validate KeyFields
      pWhereClause := '';
      MatchingStr := '';
      for KeyIndex := KeyFieldList.Count - 1 downto 0 do
      begin
        RelTableName := EasyFormatIdentifier(Database.SQLDialect,
          GetRelationTableName(TObject(KeyFieldList[KeyIndex])), False);

        if not IsEqualSQLNames(RelTableName, FormatTableName) then
        begin
          KeyFieldList.Delete(KeyIndex);
          Continue;
        end;

        RealKeyFieldName := EasyFormatIdentifier(Database.SQLDialect,
          GetRelationFieldName(TObject(KeyFieldList[KeyIndex])), False);
        FieldInfo := TableInfo.FieldInfo(RealKeyFieldName);
        if (FieldInfo = nil) then
          CanNtIncToWhere := not IsDBKeyField(KeyFieldList[KeyIndex])
        else
          CanNtIncToWhere := not FieldInfo.CanIncToWhereClause;
        if CanNtIncToWhere then
          KeyFieldList.Delete(KeyIndex)
        else
        begin
          DataFieldName := TField(KeyFieldList[KeyIndex]).FieldName;
          pWhereClause := pWhereClause + iifStr(pWhereClause = '', '', ' and ')
            + AliasTableName + '.' + RealKeyFieldName + '=' + FieldValueToStr(TField(KeyFieldList[KeyIndex]), True);
          MatchingStr := RealKeyFieldName + iifStr(MatchingStr = '', '', ',') + MatchingStr;
        end;
      end;
      if KeyFieldList.Count = 0 then
      begin
        raise Exception.Create(Format(SFIBErrorGenerationError, [CmpFullName(Self), SQLKindNames[SK], TableName]))
      end;
    finally
      KeyFieldList.Free
    end;
    OldForceIsNull := not(qoNoForceIsNull in FQSelect.Options);
    try
      if OldForceIsNull then
        FQSelect.Options := FQSelect.Options + [qoNoForceIsNull];
      SQLTxt := FQSelect.ReadySQLText(False); // SetMacro
    finally
      if OldForceIsNull then
        FQSelect.Options := FQSelect.Options - [qoNoForceIsNull]
    end;
    with FAutoUpdateOptions do
    begin
      ReadySelectSQL := SQLTxt
    end;
  end;

  // end create added where condition

  case SK of
    skModify: Result := 'Update ' + FormatTableName + ' ' + AliasTableName + ' Set';
    FIBDataSet.skInsert:
      begin
        Result := 'Insert into ' + FormatTableName + '(';
        InsValuesStr := 'values (';
      end;
    FIBDataSet.skDelete:
      begin
        Result := 'Delete from ' + FormatTableName + ' ' + AliasTableName + sLineBreak + 'where ' + pWhereClause;
        Exit;
      end;
    skRefresh:
      begin
        Result := AddToWhereClause(SQLTxt, pWhereClause, True);
        Result := SetOrderClause(Result, '');
        Exit;
      end;
    skMerge:
      begin
        Result := 'Update or insert into ' + FormatTableName + '(';
        InsValuesStr := 'values (';
      end;
  end;

  AcceptCount := 0;

  fc := FieldCount - 1;
  for i := 0 to fc do
  begin
    begin
      if (Fields[i].FieldKind <> fkData) then
        Continue;

      if SK <> FIBDataSet.skDelete then
        if FAutoUpdateOptions.UpdateOnlyModifiedFieldsInEffect then
        begin
          case SK of
            skModify:
              begin
                if not Fields[i].IsBlob then
                begin
                  case Fields[i].DataType of
                    ftLargeint:
                      if TLargeintField(Fields[i]).Value = TFIBLargeintField
                        (Fields[i]).OldValue then
                        Continue;
                    ftBCD:
                      if not TFIBBCDField(Fields[i]).FieldModified then
                        Continue;
                    ftBytes: ;
                  else
                    if Fields[i].OldValue = Fields[i].Value then
                      Continue
                  end
                end
                else if not BlobModified(Fields[i]) then
                  Continue;
              end;
            FIBDataSet.skInsert:
              if Fields[i].isNull then
                Continue;
          end;
        end;

      FieldTableName := EasyFormatIdentifier(Database.SQLDialect, GetRelationTableName(Fields[i]), False);
      FieldTableAlias := EasyFormatIdentifier(Database.SQLDialect, TableAliasForField(Fields[i].FieldName), False);
    end;

    if (FieldTableName <> FormatTableName) or (FieldTableAlias <> AliasTableName) then
      Continue
    else if FAutoUpdateOptions.ModifiedTableHaveAlias then
    begin
      if not IsEqualSQLNames(TableAliasForField(Fields[i].FieldName), AliasTableName) then
        Continue
    end;

    RealFieldName := EasyFormatIdentifier(Database.SQLDialect, GetRelationFieldName(Fields[i]), False);
    DataFieldName := Fields[i].FieldName;

    FieldInfo := TableInfo.FieldInfo(RealFieldName);
    if (FieldInfo = nil) or (FieldInfo.IsComputed and not(psCanEditComputedFields in PrepareOptions)) then
      Continue;
    Inc(AcceptCount);
    Result := Result + iifStr(AcceptCount = 1, '', ',');
    InsValuesStr := InsValuesStr + iifStr(AcceptCount = 1, '', ',');
    case SK of
      skModify: Result := Result + Indent + RealFieldName + '=' + FieldValueToStr(FBN(DataFieldName), False);
      FIBDataSet.skInsert, skMerge:
        begin
          Result := Result + Indent + RealFieldName;
          InsValuesStr := InsValuesStr + Indent + FieldValueToStr(FBN(DataFieldName), False);
        end;
    end;
  end; // end for
  if AcceptCount = 0 then
    case SK of
      skModify, skMerge: Result := '';
      FIBDataSet.skInsert: Result := 'Insert into ' + FormatTableName + ' default values';
    end
  else
    case SK of
      skModify: Result := Result + ' where ' + pWhereClause;
      FIBDataSet.skInsert: Result := Result + sLineBreak + ')' + InsValuesStr + ')';
      skMerge:
        Result := Result + sLineBreak + ')' + InsValuesStr + ')' + sLineBreak +
          'matching (' + MatchingStr + ')';
    end;
end;

function TFIBCustomDataSet.GenerateSQLText(const TableName, KeyFieldNames: string;
  SK: TFIBSQLKind; IncludeFields: TFIBIncludeFieldsToSQL = ifsAllFields;
  ReturningFields: TFIBReturningFields = []): string;
const
  Indent = '     ';
var
  i: Integer;
  pWhereClause, InsValuesStr: string;
  AcceptCount: Integer;
  RealKeyFieldName, RealFieldName: string;
  FieldTableName: string;
  FieldTableAlias: string;
  KeyFieldList: TList;
  KeyIndex: TFIBListIndex;
  FormatTableName: string;
  RelTableName: string;
  TableInfo: TFIBTableInfo;
  FieldInfo: TFIBFieldInfo;
  DataFieldName: string;
  AliasTableName: string;
  fc: Integer;
  FieldsCreated: Boolean;
  OldForceIsNull: Boolean;
  CanNtIncToWhere: Boolean;
  SQLTxt: string;
  sReturningFields: string;
  MatchingStr: string;
  ReturnOnly: Boolean;

  procedure GetFieldList(List: TList; const FieldNames: string);
  var
    Pos: Integer;
    Field: TField;
    FieldDef: TFieldDef;
  begin
    Pos := 1;
    if FieldsCreated then
      while Pos <= Length(FieldNames) do
      begin
        Field := FN(ExtractFieldName(FieldNames, Pos));
        if Field <> nil then
          List.Add(Field);
      end
    else
      while Pos <= Length(FieldNames) do
      begin
        FieldDef := FieldDefs.Find(ExtractFieldName(FieldNames, Pos));
        if FieldDef <> nil then
          List.Add(FieldDef);
      end
  end;

  function IsBlobField(Index: Integer): Boolean;
  begin
    if FieldsCreated then
      Result := Fields[Index].IsBlob
    else
      Result := FieldDefs[Index].DataType in [ftBlob, ftMemo, ftGraphic, ftFmtMemo, ftWideMemo];
  end;

  function IsMatchingField(Index: Integer): Boolean;
  var
    Name: string;
  begin
    if FieldsCreated then
      Name := GetRelationFieldName(Fields[Index])
    else
      Name := GetRelationFieldName(FieldDefs[Index]);
    Name := EasyFormatIdentifier(Database.SQLDialect, Name, False);
    Result := Pos(',' + Name + ',', ',' + MatchingStr + ',') > 0;
  end;

begin
  Result := '';
  if Length(TableName) = 0 then
    Exit;
  sReturningFields := '';
  if FAutoUpdateOptions.UpdateTableName = TableName then
  begin
    FormatTableName := FAutoUpdateOptions.ModifiedTableName;
    AliasTableName := FAutoUpdateOptions.AliasModifiedTable;
  end
  else
  begin
    with Database do
      if PosAlias(TableName) = 0 then
      begin
        FormatTableName := EasyFormatIdentifier(SQLDialect, TableName, EasyFormatsStr);
        AliasTableName := FormatTableName;
      end
      else
      begin
        FormatTableName := EasyFormatIdentifier(SQLDialect, CutTableName(TableName), EasyFormatsStr);
        AliasTableName := NormalizeIdentifier(SQLDialect, CutAlias(TableName));
      end;
  end;

  FieldsCreated := FieldCount > 0;
  if FAutoUpdateOptions.UpdateOnlyModifiedFieldsInEffect and not FieldsCreated then
    Exit;
  if not FieldsCreated then
    FieldDefs.Update;
  TableInfo := TableInfoCache.GetTableInfo(Database, FormatTableName, False);
  if TableInfo = nil then
    Exit;

  MatchingStr := '';
  if (Length(FAutoUpdateOptions.WhereCondition) = 0) or (SK = skMerge) or
    ((rfKeyFields in ReturningFields) and not(rfAll in ReturningFields)) then
  begin // begin create added where condition
    KeyFieldList := TList.Create;
    try
      GetFieldList(KeyFieldList, KeyFieldNames);
      if KeyFieldList.Count = 0 then
        Exit;

      // Validate KeyFields
      pWhereClause := '';
      for KeyIndex := KeyFieldList.Count - 1 downto 0 do
      begin
        RelTableName := EasyFormatIdentifier(Database.SQLDialect,
          GetRelationTableName(TObject(KeyFieldList[KeyIndex])), False);

        if not IsEqualSQLNames(RelTableName, FormatTableName) then
        begin
          KeyFieldList.Delete(KeyIndex);
          Continue;
        end;
        RealKeyFieldName := EasyFormatIdentifier(Database.SQLDialect,
          GetRelationFieldName(TObject(KeyFieldList[KeyIndex])), False);
        FieldInfo := TableInfo.FieldInfo(RealKeyFieldName);
        if (FieldInfo = nil) then
          CanNtIncToWhere := not IsDBKeyField(KeyFieldList[KeyIndex])
        else
          CanNtIncToWhere := not FieldInfo.CanIncToWhereClause;
        if CanNtIncToWhere then
          KeyFieldList.Delete(KeyIndex)
        else
        begin
          if FieldsCreated then
            DataFieldName := TField(KeyFieldList[KeyIndex]).FieldName
          else
            DataFieldName := TFieldDef(KeyFieldList[KeyIndex]).Name;

          pWhereClause := pWhereClause + iifStr(pWhereClause = '', '', ' and ')
            + AliasTableName + '.' + RealKeyFieldName + '=?' + EasyFormatIdentifier(Database.SQLDialect,
            'OLD_' + DataFieldName, False);
          MatchingStr := RealKeyFieldName + iifStr(MatchingStr = '', '', ',') + MatchingStr;
          if (rfKeyFields in ReturningFields) and not(rfAll in ReturningFields) then
            sReturningFields := sReturningFields + RealKeyFieldName + ','
        end;
      end;
      if KeyFieldList.Count = 0 then
      begin
        raise Exception.Create(Format(SFIBErrorGenerationError, [CmpFullName(Self), SQLKindNames[SK], TableName]))
      end;
    finally
      KeyFieldList.Free
    end;
    OldForceIsNull := not(qoNoForceIsNull in FQSelect.Options);
    try
      if OldForceIsNull then
        FQSelect.Options := FQSelect.Options + [qoNoForceIsNull];
      SQLTxt := FQSelect.ReadySQLText(False); // SetMacro
    finally
      if OldForceIsNull then
        FQSelect.Options := FQSelect.Options - [qoNoForceIsNull]
    end;
    with FAutoUpdateOptions do
    begin
      WhereCondition := pWhereClause;
      ReadySelectSQL := SQLTxt
    end;
  end
  else
  begin
    pWhereClause := FAutoUpdateOptions.WhereCondition;
    SQLTxt := FAutoUpdateOptions.ReadySelectSQL
  end;

  // end create added where condition

  case SK of
    skModify: Result := 'Update ' + FormatTableName + ' ' + AliasTableName + ' Set';
    FIBDataSet.skInsert:
      begin
        Result := 'Insert into ' + FormatTableName + '(';
        InsValuesStr := 'values (';
      end;
    FIBDataSet.skDelete:
      begin
        Result := 'Delete from ' + FormatTableName + ' ' + AliasTableName + sLineBreak + 'where ' + pWhereClause;
        Exit;
      end;
    skRefresh:
      begin
        Result := AddToWhereClause(SQLTxt, pWhereClause, True);
        Result := SetOrderClause(Result, '');
        Exit;
      end;
    skMerge:
      begin
        Result := 'Update or insert into ' + FormatTableName + '(';
        InsValuesStr := 'values (';
      end;
  end;

  AcceptCount := 0;

  if FieldsCreated then
    fc := FieldCount - 1
  else
    fc := FieldDefs.Count - 1;
  for i := 0 to fc do
  begin
    ReturnOnly := False;
    if FieldsCreated and (Fields[i].FieldKind <> fkData) then
      Continue;
    // The MATCHING columns must be in the column list
    if not ((SK = skMerge) and IsMatchingField(i)) then
      case IncludeFields of
        ifsNoBlob:
          if IsBlobField(i) then
            Continue;
        ifsOnlyBlob:
          if not IsBlobField(i) then
            Continue;
      end;
    if FieldsCreated then
    begin
      if SK <> FIBDataSet.skDelete then
        if FAutoUpdateOptions.UpdateOnlyModifiedFieldsInEffect then
        begin
          case SK of
            skModify:
              begin
                if not Fields[i].IsBlob then
                begin
                  case Fields[i].DataType of
                    ftLargeint:
                      if TLargeintField(Fields[i]).Value = TFIBLargeintField
                        (Fields[i]).OldValue then
                        Continue;
                    ftBCD:
                      if not TFIBBCDField(Fields[i]).FieldModified then
                        Continue;
                    ftBytes: ;
                  else
                    if Fields[i].OldValue = Fields[i].Value then
                      Continue
                  end
                end
                else if not BlobModified(Fields[i]) then
                  Continue;
              end;
            FIBDataSet.skInsert:
              if Fields[i].IsNull then
              begin
                // The server fills the unset field: only return it
                if not (rfAll in ReturningFields) and
                  not ((rfBlobFields in ReturningFields) and Fields[i].IsBlob) then
                  Continue;
                ReturnOnly := True;
              end;
          end;
        end;

      FieldTableName := EasyFormatIdentifier(Database.SQLDialect, GetRelationTableName(Fields[i]), False);
      FieldTableAlias := EasyFormatIdentifier(Database.SQLDialect, TableAliasForField(Fields[i].FieldName), False);
    end
    else
    begin
      FieldTableName := EasyFormatIdentifier(Database.SQLDialect, GetRelationTableName(FieldDefs[i]), False);
      FieldTableAlias := EasyFormatIdentifier(Database.SQLDialect, TableAliasForField(FieldDefs[i].Name), False);
    end;

    if (FieldTableName <> FormatTableName) or (FieldTableAlias <> AliasTableName) then
      Continue
    else if FieldsCreated and FAutoUpdateOptions.ModifiedTableHaveAlias then
    begin
      if not IsEqualSQLNames(TableAliasForField(Fields[i].FieldName), AliasTableName) then
        Continue
    end;

    if FieldsCreated then
    begin
      RealFieldName := EasyFormatIdentifier(Database.SQLDialect, GetRelationFieldName(Fields[i]), False);
      DataFieldName := Fields[i].FieldName;
    end
    else
    begin
      RealFieldName := EasyFormatIdentifier(Database.SQLDialect, GetRelationFieldName(FieldDefs[i]), False);
      DataFieldName := FieldDefs[i].Name;
    end;
    FieldInfo := TableInfo.FieldInfo(RealFieldName);
    if (FieldInfo = nil) or (FieldInfo.IsComputed and not(psCanEditComputedFields in PrepareOptions)) then
      Continue;
    if ReturnOnly then
    begin
      sReturningFields := sReturningFields + RealFieldName + ',';
      Continue;
    end;
    Inc(AcceptCount);
    Result := Result + iifStr(AcceptCount = 1, '', ',') + sLineBreak;
    InsValuesStr := InsValuesStr + iifStr(AcceptCount = 1, '', ',') + sLineBreak;
    case SK of
      skModify:
        begin
          Result := Result + Indent + RealFieldName + '=?' + EasyFormatIdentifier(Database.SQLDialect,
            'NEW_' + DataFieldName, False);
          if (rfAll in ReturningFields) then
            sReturningFields := sReturningFields + RealFieldName + ','
          else if (rfBlobFields in ReturningFields) and IsBlobField(i) then
            sReturningFields := sReturningFields + RealFieldName + ','
        end;
      FIBDataSet.skInsert, skMerge:
        begin
          Result := Result + Indent + RealFieldName;
          InsValuesStr := InsValuesStr + Indent + '?' + EasyFormatIdentifier(Database.SQLDialect,
            'NEW_' + DataFieldName, False);
          if (rfAll in ReturningFields) then
            sReturningFields := sReturningFields + RealFieldName + ','
          else if (rfBlobFields in ReturningFields) and IsBlobField(i) then
            sReturningFields := sReturningFields + RealFieldName + ','
        end;
    end;
  end; // end for
  if AcceptCount = 0 then
  begin
    // An insert without set fields still writes the row
    if SK <> FIBDataSet.skInsert then
      Exit(SNoAction);
    Result := 'Insert into ' + FormatTableName + sLineBreak + 'default values';
  end
  else
    case SK of
      skModify: Result := Result + sLineBreak + 'where ' + pWhereClause;
      FIBDataSet.skInsert: Result := Result + sLineBreak + ')' + sLineBreak + InsValuesStr + sLineBreak + ')';
      skMerge:
        Result := Result + sLineBreak + ')' + sLineBreak + InsValuesStr + sLineBreak + ')' + sLineBreak +
          'matching (' + MatchingStr + ')';
    end;
  // Firebird accepts ROWS only on UPDATE and DELETE, before RETURNING
  if FAutoUpdateOptions.UseRowsClause and (SK = skModify) then
    Result := Result + sLineBreak + 'ROWS 1';
  if Length(sReturningFields) > 0 then
  begin
    SetLength(sReturningFields, Length(sReturningFields) - 1);
    Result := Result + sLineBreak + 'RETURNING ' + sReturningFields
  end;
end;

function TFIBCustomDataSet.GenerateSQLTextWA(const TableName: string; SK: TFIBSQLKind;
  IncludeFields: TFIBIncludeFieldsToSQL = ifsAllFields): string; // Where All
begin
  Result := GenerateSQLText(TableName, AllKeyFields(TableName), SK, IncludeFields)
end;

// AutoUpdate operations

function TFIBCustomDataSet.KeyField: TField;
begin
  with FAutoUpdateOptions do
    Result := FindField(KeyFields)
end;

function TFIBCustomDataSet.SqlTextGenID: string;
begin
  with FAutoUpdateOptions do
    Result := 'SELECT GEN_ID(' + FormatIdentifier(Database.SQLDialect, GeneratorName) + ',1) FROM  RDB$DATABASE';
end;

procedure TFIBCustomDataSet.IncGenerator;
var
  kf: TField;
begin
  with FAutoUpdateOptions do
    if WhenGetGenID = wgNever then
      Exit;
  if (drsInCacheRefresh in FRunState) then
    Exit;
  if not Assigned(Database) then
    FIBError(feDatabaseNotAssigned, [CmpFullName(Self)]);
  kf := KeyField;
  if (kf = nil) or not(kf is TNumericField) then
    Exit;
  if kf.isNull then
  begin
    if (kf is TFIBBCDField) and (TFIBBCDField(kf).Size = 0) then
      TFIBBCDField(kf).asInt64 := Database.Gen_Id(FAutoUpdateOptions.GeneratorName,
        FAutoUpdateOptions.GeneratorStep, Transaction)
    else if kf is TLargeintField then
      TLargeintField(kf).AsLargeInt := Database.Gen_Id(FAutoUpdateOptions.GeneratorName,
        FAutoUpdateOptions.GeneratorStep, Transaction)
    else
      // a value out of the range of the field raises an error
      kf.AsVariant := Database.Gen_Id(FAutoUpdateOptions.GeneratorName, FAutoUpdateOptions.GeneratorStep, Transaction);
    FGeneratorBeUsed := True
  end;
end;

function TFIBCustomDataSet.AllKeyFields(const TableName: string): string;
var
  i: Integer;
begin
  Result := '';
  if TableName = '' then
    Exit;
  for i := 0 to Pred(FieldCount) do
    if not Fields[i].IsBlob then
      if GetRelationTableName(Fields[i]) = TableName then
        Result := Result + iifStr(Length(Result) > 0, ';', '') + Fields[i].FieldName;
end;

procedure TFIBCustomDataSet.GenerateUpdateBlobsSQL;
var
  BlobsSQL: string;
begin
  with FAutoUpdateOptions do
    if SeparateBlobUpdate and (BlobFieldCount > 0) then
    begin
      if FBlobsUpdate = nil then
        FBlobsUpdate := TFIBUpdateObject.Create(Self);
      with FBlobsUpdate do
      begin
        Database := Self.Database;
        Transaction := UpdateTransaction;
        ExecuteOrder := oeAfterDefault;
        KindUpdate := ukModify;
        DataSet := Self;
        BlobsSQL := GenerateSQLText(UpdateTableName, KeyFields, skModify, ifsOnlyBlob);
        // TStrings.Text ends with a line break
        if BlobsSQL <> TrimRight(SQL.Text) then
          SQL.Text := BlobsSQL;
        if (SQL.Count > 0) and (SQL[0] <> SNoAction) then
          Active := True;
      end;
    end;
end;

procedure TFIBCustomDataSet.GenerateSQLs;
var
  tmp: TFIBIncludeFieldsToSQL;
begin
  QDelete.OnSQLChanging := nil;
  QInsert.OnSQLChanging := nil;
  QUpdate.OnSQLChanging := nil;
  QRefresh.OnSQLChanging := nil;
  if FieldDefs.Count = 0 then
    FieldDefs.Update;
  with FAutoUpdateOptions do
    try
      if IsBlank(KeyFields) then
        KeyFields := PrimaryKeyFields(FAutoUpdateOptions.ModifiedTableName);
      if IsBlank(KeyFields) then
        KeyFields := AllKeyFields(FAutoUpdateOptions.ModifiedTableName);
      if IsBlank(KeyFields) then
        Exit;
      if CanChangeSQLs or (EmptyStrings(DeleteSQL)) then
        DeleteSQL.Text := GenerateSQLText(UpdateTableName, KeyFields, FIBDataSet.skDelete);

      if SeparateBlobUpdate then
        tmp := ifsNoBlob
      else
        tmp := ifsAllFields;
      if CanChangeSQLs or (EmptyStrings(UpdateSQL)) then
        UpdateSQL.Text := GenerateSQLText(UpdateTableName, KeyFields, skModify, tmp, UseReturningFields);
      if CanChangeSQLs or (EmptyStrings(InsertSQL)) then
        InsertSQL.Text := GenerateSQLText(UpdateTableName, KeyFields, FIBDataSet.skInsert, tmp, UseReturningFields);
      GenerateUpdateBlobsSQL;
      if CanChangeSQLs or (EmptyStrings(RefreshSQL)) then
        RefreshSQL.Text := GenerateSQLText(UpdateTableName, KeyFields, skRefresh);
    finally
      QDelete.OnSQLChanging := SQLChanging;
      QInsert.OnSQLChanging := SQLChanging;
      QUpdate.OnSQLChanging := SQLChanging;
      QRefresh.OnSQLChanging := SQLChanging;
    end;
end;

function TFIBCustomDataSet.CanGenerateSQLs: Boolean;
begin
  Result := Length(AutoUpdateOptions.UpdateTableName) > 0;
end;

procedure TFIBCustomDataSet.CacheInsert(Value: Variant; DoRefresh: Boolean = False);
begin
  CacheInsert([0], [Value]);
  if DoRefresh then
    Refresh
end;

procedure TFIBCustomDataSet.CacheAppend(Value: Variant; DoRefresh: Boolean = False);
begin
  CacheAppend([0], [Value]);
  if DoRefresh then
    Refresh
end;

procedure TFIBCustomDataSet.CacheModify(aFields: array of Integer; Values: array of Variant; KindModify: Byte);
var
  i: NativeInt;
begin
  CheckBrowseMode;
  Include(FRunState, drsInCacheRefresh);
  try
    case KindModify of
      0: Edit;
      1: Insert;
      2: Append;
    end;
    for i := 0 to High(Values) do
      if i > High(aFields) then
        Break
      else
        Fields[aFields[i]].Value := Values[i];
    Post;
  finally
    Exclude(FRunState, drsInCacheRefresh);
  end;
end;

procedure TFIBCustomDataSet.CacheEdit(aFields: array of Integer; Values: array of Variant);
begin
  CacheModify(aFields, Values, 0);
end;

procedure TFIBCustomDataSet.CacheAppend(aFields: array of Integer; Values: array of Variant);
begin
  CacheModify(aFields, Values, 2);
end;

procedure TFIBCustomDataSet.CacheInsert(aFields: array of Integer; Values: array of Variant);
begin
  CacheModify(aFields, Values, 1);
end;

procedure TFIBCustomDataSet.CacheRefresh(FromDataSet: TDataSet; Kind: TFIBCacheRefreshKind; FieldMap: TStrings);
var
  i: Integer;
  fn1: TField;
  Buff: TRecordBuffer;
  sfn: string;
  ForcedEdit: Boolean;
  IsReadOnlyField: Boolean;
begin
  if not(State in [dsInsert, dsEdit]) then
    Include(FRunState, drsInCacheRefresh);
  try
    ForcedEdit := not(State in [dsInsert, dsEdit]);
    if ForcedEdit then
      if Kind = frkInsert then
        Insert
      else
        Edit;
    for i := 0 to Pred(FromDataSet.FieldCount) do
    begin
      if (FieldMap <> nil) then
      begin
        sfn := FieldMap.Values[FromDataSet.Fields[i].FieldName];
        if sfn = '' then
          sfn := FromDataSet.Fields[i].FieldName;
      end
      else
        sfn := FromDataSet.Fields[i].FieldName;
      fn1 := FN(sfn);
      if fn1 <> nil then
      begin
        IsReadOnlyField := fn1.ReadOnly;
        fn1.ReadOnly := False;
        try
          fn1.Value := FromDataSet.Fields[i].Value;
        finally
          fn1.ReadOnly := IsReadOnlyField;
        end;
      end;
    end;
    if ForcedEdit then
      Post;
    Buff := GetActiveBuf;
    with PFIBRecordData(Buff)^ do
    begin
      rdFlags := Byte(cusUnmodified);
      WriteRecordCache(rdRecordNumber, Buff);
      SaveOldBuffer(Buff)
    end;
  finally
    Exclude(FRunState, drsInCacheRefresh);
  end
end;

procedure TFIBCustomDataSet.CacheRefreshByArrMap(FromDataSet: TDataSet; Kind: TFIBCacheRefreshKind; const SourceFields, DestFields: array of string);
var
  ts: TStrings;
  i, m: NativeInt;

begin
  ts := TStringList.Create;
  m := High(SourceFields);
  if High(DestFields) < m then
    m := High(DestFields);
  with ts do
    try
      for i := 0 to m do
        Values[SourceFields[i]] := DestFields[i];
      CacheRefresh(FromDataSet, Kind, ts);
    finally
      Free
    end;
end;

procedure TFIBCustomDataSet.RefreshFromQuery(RefreshQuery: TFIBQuery;
  const KeyFields: string; IsDeletedRecords: Boolean = False;
  DoAdditionalRefreshRec: Boolean = False);
var
  fl: TFIBList;
  p: TFIBXSQLVAR;
  KeyValues: array of Variant;
  SrcKeys: array of TFIBXSQLVAR;
  SrcValues: array of TFIBXSQLVAR;
  EditFields: array of Integer;
  Values: array of Variant;
  i, KeyCount, ValueCount: Integer;
  CurRec: Integer;
  CurKeys: Variant;
  OldActiveRecord: Integer;
  OldFiltered: Boolean;
begin
  fl := TFIBList.Create;
  CurRec := GetRecNo;
  DisableControls;
  DisableScrollEvents;
  OldActiveRecord := ActiveRecord;
  OldFiltered := Filtered;
  try
    if OldFiltered then
      Filtered := False; // Locate must find the records hidden by the filter
    GetDataSetFieldList(Self, fl, KeyFields);
    // Added records can take a place before the current one: restore by key
    if not IsEmpty then
      CurKeys := FieldValues[KeyFields];
    if fl.Count > 0 then
      with RefreshQuery do
      begin

        for i := 0 to Pred(Self.ParamCount) do
        begin
          p := FindParam(Self.Params[i].Name);
          if p <> nil then
            p.Value := Self.Params[i].Value
        end;

        ExecQuery;
        if Eof then
          Exit;

        KeyCount := Integer(fl.Count); // the fields of KeyFields
        SetLength(SrcKeys, KeyCount);
        for i := 0 to KeyCount - 1 do
          SrcKeys[i] := RefreshQuery.FieldByName(TField(fl.List^[i]).FieldName);

        SetLength(KeyValues, KeyCount);

        if not DoAdditionalRefreshRec then
        begin

          SetLength(SrcValues, Self.FieldCount);
          SetLength(EditFields, Self.FieldCount);
          ValueCount := 0;
          for i := 0 to Self.FieldCount - 1 do
          begin
            SrcValues[ValueCount] := RefreshQuery.FindField(Self.Fields[i].FieldName);
            if SrcValues[ValueCount] <> nil then
            begin
              EditFields[ValueCount] := i;
              Inc(ValueCount)
            end;
          end;
          SetLength(SrcValues, ValueCount);
          SetLength(EditFields, ValueCount);
          SetLength(Values, ValueCount);
        end
        else
        begin
          ValueCount := KeyCount;
          SetLength(SrcValues, ValueCount);
          SetLength(EditFields, ValueCount);
          SetLength(Values, ValueCount);
          for i := 0 to ValueCount - 1 do
          begin
            EditFields[i] := TField(fl.List^[i]).Index;
            SrcValues[i] := RefreshQuery.FindField
              (TField(fl.List^[i]).FieldName);
          end
        end;

        if not GoToFirstRecordOnExecute then
          Next;
        while not Eof do
        begin
          for i := 0 to KeyCount - 1 do
            KeyValues[i] := SrcKeys[i].Value;

          if Locate(KeyFields, KeyValues, []) then
          begin
            if IsDeletedRecords then
              CacheDelete
            else if not DoAdditionalRefreshRec then
            begin
              for i := 0 to ValueCount - 1 do
                Values[i] := SrcValues[i].Value;
              CacheEdit(EditFields, Values)
            end
          end // Locate
          else if not IsDeletedRecords then
          begin
            for i := 0 to ValueCount - 1 do
              Values[i] := SrcValues[i].Value;
            CacheAppend(EditFields, Values);
            if Sorted then
              MoveRecordToOrderPos;
          end;
          if DoAdditionalRefreshRec and not IsDeletedRecords then
            Refresh; // For Record which anymore approach conditions

          Next;
        end
      end
  finally
    if VarIsEmpty(CurKeys) or not Locate(KeyFields, CurKeys, []) then
      Recno := CurRec;
    if OldFiltered then
      Filtered := True;
    SetRecordPosInBuffer(OldActiveRecord);
    EnableControls;
    EnableScrollEvents;
    fl.Free
  end
end;

procedure TFIBCustomDataSet.RefreshFromDataSet(RefreshDataSet: TDataSet;
  const KeyFields: string; IsDeletedRecords: Boolean = False;
  DoAdditionalRefreshRec: Boolean = False);
var
  fl: TFIBList;
  p: TFIBXSQLVAR;
  KeyValues: array of Variant;
  SrcKeys: array of TField;
  i, KeyCount: Integer;
  CurRec: Integer;
  CurKeys: Variant;
  OldActiveRecord: Integer;
  OldFiltered: Boolean;
begin
  fl := TFIBList.Create;
  CurRec := GetRecNo;
  DisableControls;
  DisableScrollEvents;
  OldActiveRecord := ActiveRecord;
  OldFiltered := Filtered;
  try
    if OldFiltered then
      Filtered := False; // Locate must find the records hidden by the filter
    GetDataSetFieldList(Self, fl, KeyFields);
    // Added records can take a place before the current one: restore by key
    if not IsEmpty then
      CurKeys := FieldValues[KeyFields];

    if not RefreshDataSet.Active then
    begin
      if RefreshDataSet is TFIBDataSet then
        for i := 0 to Pred(Self.ParamCount) do
        begin
          p := TFIBDataSet(RefreshDataSet).Params.ByName[Self.Params[i].Name];
          if p <> nil then
            p.Value := Self.Params[i].Value
        end;
      RefreshDataSet.Open
    end;

    KeyCount := Integer(fl.Count); // the fields of KeyFields
    SetLength(SrcKeys, KeyCount);
    for i := 0 to KeyCount - 1 do
      SrcKeys[i] := RefreshDataSet.FieldByName(TField(fl.List^[i]).FieldName);
    SetLength(KeyValues, KeyCount);

    RefreshDataSet.First;
    while not RefreshDataSet.Eof do
    begin
      for i := 0 to KeyCount - 1 do
        KeyValues[i] := SrcKeys[i].Value;

      if Locate(KeyFields, KeyValues, []) then
      begin
        if IsDeletedRecords then
          CacheDelete
        else
          CacheRefresh(RefreshDataSet, frkEdit, nil);
      end
      else if not IsDeletedRecords then
      begin
        CacheRefresh(RefreshDataSet, frkInsert, nil);
      end;

      if DoAdditionalRefreshRec and not IsDeletedRecords then
        Refresh; // For Record which anymore approach conditions

      RefreshDataSet.Next
    end;

  finally
    if VarIsEmpty(CurKeys) or not Locate(KeyFields, CurKeys, []) then
      Recno := CurRec;
    if OldFiltered then
      Filtered := True;
    SetRecordPosInBuffer(OldActiveRecord);
    EnableControls;
    EnableScrollEvents;
    fl.Free
  end;

end;

function TFIBCustomDataSet.RecordFieldAsFloat(Field: TField; RecNumber: Integer; IsVisibleRecordNum: Boolean = True): Double;
begin
  Result := 0;
  if IsVisibleRecordNum then
    RecNumber := VisibleRecnoToRecno(RecNumber);
  if (RecNumber < 0) or (RecNumber >= FRecordCount) then
    Exit;
  FInspectRecNo := RecNumber;
  try
    FTypeDispositionField := dfRRecNumber;
    Result := Field.AsFloat;
  finally
    FTypeDispositionField := dfNormal
  end;
end;

// IProviderSupport

{$IFDEF C24}
function TFIBCustomDataSet.PSGetQuoteChar: string;
{$ELSE}
function TFIBCustomDataSet.PSGetQuoteCharW: WideString;
{$ENDIF}
begin
  Result := '';
  if Assigned(Database) and (Database.SQLDialect = 3) then
    Result := '"'
end;

{$IFDEF C24}
function TFIBCustomDataSet.PSGetTableName: string;
{$ELSE}
function TFIBCustomDataSet.PSGetTableNameW: WideString;
{$ENDIF}
var
  ts: TStrings;
begin
  Result := '';
  ts := TStringList.Create;
  try
    AllSQLTables(QSelect.ReadySQLText(False), ts);
    if ts.Count = 0 then
      Exit;
    if ts.IndexOf(AutoUpdateOptions.UpdateTableName) <> -1 then
      Result := AutoUpdateOptions.UpdateTableName
    else
      Result := ts[0]
  finally
    ts.Free;
  end;
end;

{$IFDEF C24}
function TFIBCustomDataSet.PSGetKeyFields: string;
{$ELSE}
function TFIBCustomDataSet.PSGetKeyFieldsW: WideString;
{$ENDIF}
begin
{$IFDEF C24}
  Result := inherited PSGetKeyFields;
{$ELSE}
  Result := inherited PSGetKeyFieldsW;
{$ENDIF}
  if Result = '' then
    Result := FAutoUpdateOptions.KeyFields;
end;

procedure TFIBCustomDataSet.PSSetCommandText(const CommandText: {$IFDEF C24}string{$ELSE}WideString{$ENDIF});
begin
  ClearMidasCommand;
  if (CommandText = FIBCommitCommand) or (CommandText = FIBRollbackCommand) or
    (CommandText = FIBInTransactionCommand) then
    FMidasCommandText := CommandText
  else if CommandText <> '' then
    SelectSQL.Text := CommandText;
end;

{$IFDEF C24}
function TFIBCustomDataSet.PSGetCommandText: string;
{$ELSE}
function TFIBCustomDataSet.PSGetCommandTextW: WideString;
{$ENDIF}
begin
  if FMidasCommandText = '' then
    Result := SelectSQL.Text
  else
    Result := FMidasCommandText
end;

function TFIBCustomDataSet.PSGetUpdateException(E: Exception; Prev: EUpdateError): EUpdateError;
var
  ErrC: Integer;
begin
  if E is EFIBError then
  begin
    if Prev <> nil then
      ErrC := Prev.ErrorCode
    else
      ErrC := 0;
    with EFIBError(E) do
      Result := EUpdateError.Create(Message, '', IBErrorCode, ErrC, E)
  end
  else
    Result := inherited PSGetUpdateException(E, Prev);
end;

function TFIBCustomDataSet.PSInTransaction: Boolean;
begin
  Result := UpdateTransaction.InTransaction;
end;

function TFIBCustomDataSet.PSIsSQLBased: Boolean;
begin
  Result := True;
end;

function TFIBCustomDataSet.PSIsSQLSupported: Boolean;
begin
  Result := True;
end;

procedure TFIBCustomDataSet.PSStartTransaction;
begin
  if not Assigned(Database) then
    FIBError(feDatabaseNotAssigned, [CmpFullName(Self)]);
  if not Assigned(UpdateTransaction) then
    FIBError(feTransactionNotAssigned, [CmpFullName(Self)]);
  if not Database.Connected then
    Database.Open;
  if not UpdateTransaction.InTransaction then
    UpdateTransaction.StartTransaction;
end;

procedure TFIBCustomDataSet.PSEndTransaction(Commit: Boolean);
begin
  if Assigned(UpdateTransaction) and UpdateTransaction.InTransaction then
    if Commit then
      UpdateTransaction.Commit
    else
      UpdateTransaction.RollBack
end;

function TFIBCustomDataSet.PSUpdateRecord(UpdateKind: TUpdateKind; Delta: TDataSet): Boolean;

var
  UpdateAction: TFIBUpdateAction;
  j: TFIBListIndex;
  UpdQry, MainQry: TFIBQuery;
  CurParam: TFIBXSQLVAR;
  ListUO: TList;
  NewBcd, OldBcd: TBcd;
  NoAction: Boolean;

  procedure ExecUpdate;
  var
    i: Integer;
    OldVal, NewVal: Variant;

    procedure SetParam;
    var
      lValue: Int64;
      lScale: Byte;
      pValue: PBcd;
    begin
      if CurParam <> nil then
        case Delta.Fields[i].DataType of
          ftGuid:
            if VarIsEmpty(NewVal) then
              CurParam.asGuid := StringAsGuid(AnsiString(OldVal))
            else if VarToStr(NewVal) <> '' then
              CurParam.asGuid := StringAsGuid(AnsiString(NewVal))
            else
              CurParam.Clear;
          ftBCD:
            begin
              // Avoid variants
              if VarIsEmpty(NewVal) then
              begin
                if VarIsNull(OldVal) then
                begin
                  CurParam.isNull := True;
                  Exit;
                end;
                pValue := @OldBcd;
              end
              else
              begin
                if VarIsNull(NewVal) then
                begin
                  CurParam.isNull := True;
                  Exit;
                end;
                pValue := @NewBcd;
              end;
              BCDToInt64WithScale(pValue^, lValue, lScale);
              CurParam.asInt64 := lValue;
              CurParam.Data.sqlscale := Short(-lScale);
            end;
        else
          if VarIsEmpty(NewVal) then
            CurParam.Value := OldVal
          else
            CurParam.Value := NewVal;
        end
    end;

  begin
    UpdQry.Prepare;
    for i := 0 to Pred(Delta.FieldCount) do
      with Delta.Fields[i] do
      begin
        if (UpdateKind = ukInsert) and (pfInKey in ProviderFlags) and (FieldName = AutoUpdateOptions.KeyFields) and
          (AutoUpdateOptions.GeneratorName <> '') and (AutoUpdateOptions.WhenGetGenID <> wgNever) then
        begin
          OldVal := unAssigned;
          NewVal := Database.Gen_Id(FAutoUpdateOptions.GeneratorName, FAutoUpdateOptions.GeneratorStep, Transaction)
        end
        else if (DataType <> ftBCD) then
        begin
          OldVal := OldValue;
          NewVal := NewValue;
        end
        else
        begin
          try
            OldVal := OldValue;
          except
            on E: EOverFlow do
              OldVal := unAssigned
              // For read OldIsNull

          end;
          try
            NewVal := NewValue;
          except
            // For read NewIsNull
            on E: EOverFlow do
              NewVal := unAssigned
          end;

          if not VarIsNull(OldVal) then
            if GetBCDFieldData(Delta.Fields[i], True, OldBcd) then
              OldVal := '';
          if not VarIsNull(NewVal) then
            if GetBCDFieldData(Delta.Fields[i], False, NewBcd) then
              NewVal := '';
        end;

        CurParam := UpdQry.FindParam(FieldName);
        SetParam;
        CurParam := UpdQry.FindParam('NEW_' + FieldName);
        SetParam;
        CurParam := UpdQry.FindParam('OLD_' + FieldName);
        NewVal := unAssigned;
        SetParam;
      end;
    UpdQry.ExecQuery;
  end;

begin
  Result := False;
  if Assigned(OnUpdateRecord) then
  begin
    UpdateAction := uaFail;
    if Assigned(FOnUpdateRecord) then
    begin
      FOnUpdateRecord(Delta, UpdateKind, UpdateAction);
      Result := UpdateAction = uaApplied;
    end;
  end
  else
  begin
    case UpdateKind of
      ukModify: MainQry := QUpdate;
      ukInsert: MainQry := QInsert;
    else
      MainQry := QDelete;
    end;
    // UpdateOnlyModifiedFields: the statement of the last direct post holds only the fields it changed
    with FAutoUpdateOptions do
      if (UpdateKind <> ukDelete) and UpdateOnlyModifiedFieldsInEffect and (KeyFields <> '') and
        (UpdateTableName <> '') then
      begin
        UpdateOnlyModifiedFields := False;
        try
          if UpdateKind = ukModify then
            MainQry.SQL.Text := GenerateSQLText(UpdateTableName, KeyFields, skModify)
          else
            MainQry.SQL.Text := GenerateSQLText(UpdateTableName, KeyFields, FIBDataSet.skInsert);
        finally
          UpdateOnlyModifiedFields := True;
        end;
      end;
    // No Action sends nothing and the row counts as applied, as in a direct post or delete
    NoAction := (MainQry.SQL.Count > 0) and (MainQry.SQL[0] = SNoAction);
    if NoAction and (UpdateKind = ukDelete) then
      Exit(True);
    ListUO := UpdateObjectsList(UpdateKind);
    for j := 0 to Pred(ListUO.Count) do
      with TFIBUpdateObject(ListUO[j]) do
        if Active and (ExecuteOrder = oeBeforeDefault) and (not EmptyStrings(SQL)) and (SQL[0] <> SNoAction) then
        begin
          UpdQry := TFIBUpdateObject(ListUO[j]);
          ExecUpdate;
          Result := True;
        end;
    Result := Result or (MainQry.SQL.Count > 0);
    if not EmptyStrings(MainQry.SQL) and not NoAction then
    begin
      UpdQry := MainQry;
      ExecUpdate;
    end;
    for j := 0 to Pred(ListUO.Count) do
      with TFIBUpdateObject(ListUO[j]) do
        if Active and (ExecuteOrder = oeAfterDefault) and (not EmptyStrings(SQL)) and (SQL[0] <> SNoAction) then
        begin
          UpdQry := TFIBUpdateObject(ListUO[j]);
          ExecUpdate;
          Result := True;
        end;
  end;
  if Result and AutoCommit then
    AutoCommitUpdateTransaction
end;

function TFIBCustomDataSet.PSExecuteStatement(const ASQL:
  {$IFDEF C24} string{$ELSE} WideString{$ENDIF}; AParams: TParams;
  ResultSet: Pointer = nil): Integer;
var
  FDataSet: TFIBDataSet;
  StatementQuery: TFIBQuery;
  i, j: Integer;
  sqlStr: string;

  procedure AssignParams(Qry: TFIBQuery);
  var
    i: Integer;
  begin
    for i := 0 to AParams.Count - 1 do
      Qry.Params[i].Value := AParams[i].Value;
  end;

begin
  // Create SQLText
  sqlStr := ASQL;
  j := 0;
  repeat
    i := PosCh('?', sqlStr);
    if i > 0 then
    begin
      sqlStr := FastCopy(sqlStr, 1, i - 1) + ':Param' + IntToStr(j) + FastCopy(sqlStr, i + 1, MaxInt);
      Inc(j);
    end;
  until i = 0;

  if ResultSet = nil then
  begin
    // shared by the query cache: keeps the Session value, a StatementTimeout would leak to other users
    StatementQuery := GetQueryForUse(Database, UpdateTransaction, sqlStr);
    try
      AssignParams(StatementQuery);
      StatementQuery.ExecQuery;
      if StatementQuery.SQLType = SQLSelect then
      begin
        while not StatementQuery.Eof do
          StatementQuery.Next;
        Result := StatementQuery.RecordCount;
      end
      else
        Result := StatementQuery.RowsAffected;
    finally
      FreeQueryForUse(StatementQuery);
    end;
  end
  else
  begin
    FDataSet := TFIBDataSet.Create(nil);
    try
      FDataSet.Database := Database;
      FDataSet.Transaction := Transaction;
      FDataSet.StatementTimeout := StatementTimeout;
      if not Transaction.InTransaction then
        Transaction.StartTransaction;

      FDataSet.SelectSQL.Text := sqlStr;

      AssignParams(FDataSet.QSelect);
      FDataSet.Open;
      if FDataSet.QSelect.SQLType = SQLSelect then
      begin
        FDataSet.FetchAll;
        Result := FDataSet.RecordCount;
      end
      else
        Result := FDataSet.QSelect.RowsAffected;
    finally
      if Assigned(ResultSet) then
        TDataSet(ResultSet^) := FDataSet
      else
        FDataSet.Free;
    end;
  end;

end;

procedure TFIBCustomDataSet.ClearMidasCommand;
begin
  FMidasCommandText := '';
  FMidasOutParamsPending := False;
end;

procedure TFIBCustomDataSet.PSReset;
begin
  inherited PSReset;
  ClearMidasCommand;
  if Active then
  begin
    CloseOpen(False)
  end;
end;

procedure TFIBCustomDataSet.PSExecute;
var
  Command: WideString;
begin
  if FMidasCommandText = '' then
  begin
    QSelect.ExecQuery;
    Exit;
  end;
  // cleared first, so a failed command is not run again by the next empty command text
  Command := FMidasCommandText;
  ClearMidasCommand;
  if FMidasOutParams = nil then
    FMidasOutParams := TParams.Create
  else
    FMidasOutParams.Clear;
  if Command = FIBCommitCommand then
    UpdateTransaction.Commit
  else if Command = FIBRollbackCommand then
    UpdateTransaction.RollBack
  else
    FMidasOutParams.CreateParam(ftBoolean, FIBInTransactionParam, ptOutput).AsBoolean :=
      UpdateTransaction.InTransaction;
  FMidasOutParamsPending := True;
end;

function TFIBCustomDataSet.PSGetParams: TParams;
var
  i: Integer;
  CurParam: TParam;
  FldType: TFieldType;
begin
  if FMidasCommandText <> '' then
  begin
    Result := nil;
    Exit;
  end;
  if FMidasOutParamsPending then
  begin
    // the provider reads the output of a command once, right after PSExecute
    FMidasOutParamsPending := False;
    Result := FMidasOutParams;
    Exit;
  end;

  if (FParams = nil) then
    FParams := TParams.Create
  else
    FParams.Clear;
  Result := FParams;
  for i := 0 to Pred(Params.Count) do
  begin
    case Params[i].SQLType of
      SQL_TEXT, SQL_VARYING: FldType := ftString;
      SQL_DOUBLE, SQL_FLOAT: FldType := ftFloat;
      SQL_SHORT: FldType := ftSmallint;
      SQL_LONG: FldType := ftInteger;
      SQL_INT64:
        if Params[i].Scale = 0 then
          FldType := ftLargeint
        else if Params[i].Scale <= -4 then
          FldType := ftBCD
        else
          FldType := ftFloat;
      SQL_TIMESTAMP, SQL_TIMESTAMP_TZ, SQL_TIMESTAMP_TZ_EX: FldType := ftDateTime;
      SQL_TYPE_TIME, SQL_TIME_TZ, SQL_TIME_TZ_EX: FldType := ftTime;
      SQL_TYPE_DATE: FldType := ftDate;
      SQL_INT128, SQL_DEC16, SQL_DEC34: FldType := ftFMTBcd;
      SQL_BOOLEAN, IB_SQL_BOOLEAN: FldType := ftBoolean;
      SQL_BLOB, SQL_ARRAY: FldType := ftBlob;
    else
      FldType := ftString;
    end;
    CurParam := FParams.CreateParam(FldType, Params[i].Name, ptInput);
    CurParam.Value := Params[i].Value
  end;
end;

procedure TFIBCustomDataSet.PSSetParams(AParams: TParams);
var
  i: Integer;
  CurParam: TFIBXSQLVAR;
begin
  if not QSelect.Prepared then
    QSelect.Prepare;
  if Assigned(AParams) then
    for i := 0 to Pred(AParams.Count) do
    begin
      CurParam := FindParam(AParams[i].Name);
      if CurParam <> nil then
        CurParam.Value := AParams[i].Value;
    end;
end;

function TFIBCustomDataSet.GetFIBVersion: string;
begin
  Result := FIBVersionString;
end;

procedure TFIBCustomDataSet.SetFIBVersion(const Value: string);
begin

end;

procedure TFIBCustomDataSet.ParseParamToFieldsLinks(Dest: TStrings);
var
  i, p: Integer;
  s, S1: string;
  TableAlias: string;
  tf: TField;
begin
  s := SelectSQL.Text;
  for i := 0 to Params.Count - 1 do
  begin
    S1 := FastTrim(GetLinkFieldName(s, Params[i].Name));
    if S1 <> '' then
    begin
      p := PosCh('.', S1);
      if p > 0 then
      begin
        TableAlias := Copy(S1, 1, p - 1);
        S1 := FastCopy(S1, p + 1, MaxInt);
        DoTrim(TableAlias);
        DoTrim(S1);
        TableAlias := TableByAlias(s, TableAlias);
        if (S1 <> '') and (S1[1] <> '"') then
          S1 := FastUpperCase(S1);
        tf := FieldByOrigin(TableAlias, S1);
        if Assigned(tf) then
          S1 := tf.FieldName
      end
      else
      begin
        TableAlias := '';
        DoTrim(S1);
      end;
      if S1 <> '' then
        Dest.Values[S1] := Params[i].Name;
    end;
  end;
end;

constructor TFIBUpdateObject.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ParamCheck := True;
  FActive := True;
end;

destructor TFIBUpdateObject.Destroy;
begin
  if FDataSet <> nil then
    FDataSet.RemoveUpdateObject(Self);
  inherited Destroy;
end;

procedure TFIBUpdateObject.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if Operation = opRemove then
  begin
    if AComponent = FDataSet then
      FDataSet := nil;
  end;
  inherited Notification(AComponent, Operation)
end;

procedure TFIBUpdateObject.SetDataSet(Value: TFIBCustomDataSet);
begin
  if Value = FDataSet then
    Exit;
  if FDataSet <> nil then
    FDataSet.RemoveUpdateObject(Self);
  if Value <> nil then
    Value.AddUpdateObject(Self);
  FDataSet := Value;
  if FDataSet <> nil then
  begin
    FDataSet.FreeNotification(Self);
    if Database = nil then
      Database := FDataSet.Database;
    if Transaction = nil then
      Transaction := FDataSet.Transaction;
  end;
end;

procedure TFIBUpdateObject.SetOrderInList(Value: Integer);
begin
  FOrderInList := Value;
  if FDataSet <> nil then
    FDataSet.AddUpdateObject(Self)
end;

procedure TFIBUpdateObject.SetKindUpdate(Value: TUpdateKind);
begin
  if Value = FKindUpdate then
    Exit;
  if FDataSet <> nil then
  begin
    FDataSet.RemoveUpdateObject(Self);
    FKindUpdate := Value;
    FDataSet.AddUpdateObject(Self);
  end
  else
    FKindUpdate := Value;
end;

procedure TFIBUpdateObject.ChangeOrderInList(NewOrder: Integer);
begin
  FOrderInList := NewOrder;
end;

procedure TFIBUpdateObject.Apply;
begin
  if not Active or (FDataSet = nil) or EmptyStrings(SQL) then
    Exit;
  with FDataSet do
  begin
    ExecUpdateObjects(FKindUpdate, Pointer(ActiveBuffer), FExecuteOrder);
  end;
end;

end.
