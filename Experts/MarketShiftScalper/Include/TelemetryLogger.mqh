//+------------------------------------------------------------------+
//|                                             TelemetryLogger.mqh  |
//|     Structured Console + CSV Telemetry for Monitoring/Analytics    |
//+------------------------------------------------------------------+
#property strict

class CTelemetryLogger
{
private:
   string m_prefix;
   bool   m_csvEnabled;
   int    m_fileHandle;

   void WriteCsv(const string level, const string msg)
   {
      if(!m_csvEnabled || m_fileHandle == INVALID_HANDLE) return;
      FileWriteString(m_fileHandle,
                      StringFormat("%s,%s,%s,%.2f,%.2f\r\n",
                                   TimeToString(TimeCurrent(), TIME_DATE|TIME_SECONDS),
                                   level, msg,
                                   AccountInfoDouble(ACCOUNT_BALANCE),
                                   AccountInfoDouble(ACCOUNT_EQUITY)));
      FileFlush(m_fileHandle);
   }

public:
   CTelemetryLogger() : m_csvEnabled(false), m_fileHandle(INVALID_HANDLE) {}

   void Init(const string prefix, const bool csvEnabled)
   {
      m_prefix     = prefix;
      m_csvEnabled = csvEnabled;
      if(m_csvEnabled)
      {
         string fname = m_prefix + "_telemetry.csv";
         m_fileHandle = FileOpen(fname, FILE_WRITE|FILE_READ|FILE_CSV|FILE_SHARE_READ|FILE_COMMON, ',');
         if(m_fileHandle != INVALID_HANDLE)
         {
            FileSeek(m_fileHandle, 0, SEEK_END);
            if(FileTell(m_fileHandle) == 0)
               FileWriteString(m_fileHandle, "timestamp_utc_srv,level,message,balance,equity\r\n");
         }
      }
   }

   void Close()
   {
      if(m_fileHandle != INVALID_HANDLE)
      {
         FileClose(m_fileHandle);
         m_fileHandle = INVALID_HANDLE;
      }
   }

   void LogInfo(const string msg)  { Print("[", m_prefix, "][INFO] ", msg);  WriteCsv("INFO", msg); }
   void LogWarn(const string msg)  { Print("[", m_prefix, "][WARN] ", msg);  WriteCsv("WARN", msg); }
   void LogError(const string msg) { Print("[", m_prefix, "][ERROR] ", msg); WriteCsv("ERROR", msg); }

   void LogTrade(const string side, const double lots, const double px,
                 const double sl, const double tp, const double rr, const ulong orderId)
   {
      string msg = StringFormat("EXEC %s order=%I64u lots=%.2f px=%.5f sl=%.5f tp=%.5f rr=%.2f",
                                side, orderId, lots, px, sl, tp, rr);
      Print("[", m_prefix, "][TRADE] ", msg);
      WriteCsv("TRADE", msg);
   }
};
