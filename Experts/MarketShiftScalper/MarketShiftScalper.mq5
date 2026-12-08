//+------------------------------------------------------------------+
//|                                       MarketShiftScalper.mq5     |
//|     Multi-TF Market Shift Scalper (H1 Bias / M15 Zone / M5 Entry)  |
//+------------------------------------------------------------------+
#property copyright "MT5 Algorithmic Engineering"
#property version   "1.00"
#property strict

#include <Trade/Trade.mqh>
#include "Include/TelemetryLogger.mqh"
#include "Include/RiskManager.mqh"
#include "Include/ExecutionGuard.mqh"
#include "Include/StrategyEngine.mqh"

//--- Input Parameters: Strategy & Timeframes
input group "=== Strategy & Timeframes ==="
input ENUM_TIMEFRAMES InpBiasTF           = PERIOD_H1;    // Bias / Market Structure TF
input ENUM_TIMEFRAMES InpZoneTF           = PERIOD_M15;   // Location / Zone TF
input ENUM_TIMEFRAMES InpEntryTF          = PERIOD_M5;    // Entry Trigger TF
input int             InpSwingLookback    = 24;           // External Swing Lookback (bars)
input int             InpInternalLookback = 8;            // Internal Structure Lookback (bars)
input int             InpZoneLookback     = 30;           // Zone Scan Lookback (bars)
input double          InpMinImpulseAtr    = 1.5;          // Min Impulse Move (x ATR on Zone TF)
input double          InpZoneBufferAtr    = 0.15;         // Zone Boundary Padding (x ATR)
input bool            InpRequireEquilibrium = true;       // Require Premium (Sell) / Discount (Buy)
input double          InpMinRiskReward    = 2.0;          // Minimum Risk-to-Reward Ratio
input double          InpSlBufferAtr      = 0.20;         // Stop-Loss Buffer Beyond Swing/Zone (x ATR)
input bool            InpAllowCounterSwing= false;        // Allow Internal Pullback Counter-Swing

//--- Input Parameters: Risk Management
input group "=== Risk Management ==="
input bool            InpUseDynamicRisk   = true;         // True: Risk % of Equity | False: Fixed Lot
input double          InpRiskPercent      = 0.75;         // Risk Per Trade (% Equity, e.g., 0.5 - 1.0)
input double          InpFixedLot         = 0.01;         // Fixed Lot Size (if dynamic risk false)
input double          InpMaxLot           = 5.00;         // Hard Cap Lot Size
input int             InpMaxOpenTrades    = 1;            // Max Concurrent EA Positions
input int             InpMaxDailyTrades   = 3;            // Max Trades Per Day
input double          InpMaxDailyLossPct  = 2.0;          // Max Daily Loss Circuit Breaker (% Day Start)
input double          InpMaxDailyProfitPct= 5.0;          // Max Daily Profit Lock (% Day Start)
input bool            InpUseBreakEven     = true;         // Move SL to Break-Even
input double          InpBreakEvenAtR     = 1.0;          // Trigger BE at X * Initial Risk (R)
input double          InpBreakEvenPadPts  = 10.0;         // BE Lock Offset (points)
input bool            InpUseTrailingStop  = true;         // Enable Step Trailing Stop
input double          InpTrailStartR      = 1.5;          // Start Trailing at X * Initial Risk (R)
input double          InpTrailStepAtr     = 0.5;          // Trailing Distance (x Entry TF ATR)

//--- Input Parameters: Execution, Session & Failsafes
input group "=== Execution, Session & Failsafes ==="
input ulong           InpMagicNumber      = 20261208;     // Unique EA Magic Number
input int             InpMaxSpreadPts     = 45;           // Max Allowed Spread (points)
input ulong           InpMaxSlippagePts   = 30;           // Max Order Deviation (points)
input bool            InpUseSessionFilter = true;         // Enable Trading Session Window
input int             InpSessionStartHour = 9;            // Session Start Hour (Server Time, e.g., London)
input int             InpSessionEndHour   = 17;           // Session End Hour (Server Time)
input bool            InpUseNewsBlackout  = true;         // Enable High-Impact News Window Guard
input int             InpNewsWindowHours  = 1;            // News Guard Window (hours around high-vol spikes)
input double          InpNewsSpikeAtrMult = 3.5;          // Volatility Spike Threshold (x ATR)
input int             InpMaxConsecErrors  = 5;            // Max Consecutive Broker Errors Before Halt
input string          InpSymbolSuffix     = "";           // Optional Broker Symbol Suffix (e.g., .pro, m)
input bool            InpEnableCsvLog     = true;         // Write Trade/Error Telemetry CSV

//--- Global Component Instances
CTrade           g_trade;
CTelemetryLogger g_logger;
CRiskManager     g_risk;
CExecutionGuard  g_guard;
CStrategyEngine  g_engine;

string           g_activeSymbol = "";
datetime         g_lastBarTime   = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   g_activeSymbol = (StringLen(InpSymbolSuffix) > 0 && StringFind(_Symbol, InpSymbolSuffix) < 0)
                    ? _Symbol + InpSymbolSuffix
                    : _Symbol;

   if(!SymbolSelect(g_activeSymbol, true))
   {
      PrintFormat("FATAL: Failed to select symbol '%s' (err=%d)", g_activeSymbol, GetLastError());
      return INIT_FAILED;
   }

   if(InpMinRiskReward < 1.0 || InpRiskPercent <= 0.0 || InpRiskPercent > 10.0)
   {
      Print("FATAL: Invalid strategy or risk inputs.");
      return INIT_PARAMETERS_INCORRECT;
   }

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePts);
   g_trade.SetAsyncMode(false);

   g_logger.Init("MarketShiftScalper", InpEnableCsvLog);
   g_risk.Init(g_activeSymbol, InpMagicNumber, InpUseDynamicRisk, InpRiskPercent,
               InpFixedLot, InpMaxLot, InpMaxOpenTrades, InpMaxDailyTrades,
               InpMaxDailyLossPct, InpMaxDailyProfitPct);
   g_guard.Init(g_activeSymbol, InpMagicNumber, InpMaxSpreadPts, InpUseSessionFilter,
                InpSessionStartHour, InpSessionEndHour, InpUseNewsBlackout,
                InpNewsWindowHours, InpNewsSpikeAtrMult, InpMaxConsecErrors);

   if(!g_engine.Init(g_activeSymbol, InpBiasTF, InpZoneTF, InpEntryTF,
                     InpSwingLookback, InpInternalLookback, InpZoneLookback,
                     InpMinImpulseAtr, InpZoneBufferAtr, InpRequireEquilibrium,
                     InpMinRiskReward, InpSlBufferAtr, InpAllowCounterSwing))
   {
      Print("FATAL: Strategy engine failed to initialize indicator handles.");
      return INIT_FAILED;
   }

   g_logger.LogInfo(StringFormat("Initialized on %s | Magic=%I64u", g_activeSymbol, InpMagicNumber));
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   g_engine.Deinit();
   g_logger.LogInfo(StringFormat("Deinitialized (reason=%d)", reason));
   g_logger.Close();
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   // 1. Update daily equity baseline and manage active positions on every tick
   g_risk.SyncDailyState();
   if(InpUseBreakEven || InpUseTrailingStop)
   {
      g_risk.ManageOpenPositions(g_trade, g_engine.GetEntryAtr(),
                                 InpUseBreakEven, InpBreakEvenAtR, InpBreakEvenPadPts,
                                 InpUseTrailingStop, InpTrailStartR, InpTrailStepAtr,
                                 g_logger);
   }

   // 2. Evaluate new signals strictly on newly closed EntryTF candle
   datetime currentBarTime = iTime(g_activeSymbol, InpEntryTF, 0);
   if(currentBarTime == 0 || currentBarTime == g_lastBarTime)
      return;
   g_lastBarTime = currentBarTime;

   // 3. Failsafe & risk circuit-breaker checks
   string blockReason = "";
   if(g_guard.IsHalted(blockReason))
   {
      g_logger.LogWarn("Trading halted: " + blockReason);
      return;
   }
   if(!g_guard.CanTradeNow(blockReason))
   {
      g_logger.LogInfo("Trade skipped by guard: " + blockReason);
      return;
   }
   if(!g_risk.CanOpenNewTrade(blockReason))
   {
      g_logger.LogInfo("Trade skipped by risk manager: " + blockReason);
      return;
   }

   // 4. Evaluate H1 -> M15 -> M5 Market Shift setup
   SSignal signal;
   ZeroMemory(signal);
   if(!g_engine.EvaluateSignal(signal))
      return;

   // 5. Compute dynamic lot size & execute with retry/error handling
   double lots = g_risk.CalculateLotSize(signal.entryPrice, signal.stopLoss);
   if(lots <= 0.0)
   {
      g_logger.LogWarn("Calculated lot size <= 0; skipping trade.");
      return;
   }

   if(!g_guard.ExecuteOrder(g_trade, signal, lots, g_logger))
   {
      g_logger.LogError(StringFormat("Order execution failed for %s", g_activeSymbol));
      return;
   }

   g_risk.RecordTradeOpened();
   g_logger.LogInfo(StringFormat("OPENED %s lots=%.2f entry=%.5f sl=%.5f tp=%.5f rr=%.2f",
                                 (signal.isBuy ? "BUY" : "SELL"),
                                 lots, signal.entryPrice, signal.stopLoss, signal.takeProfit, signal.rr));
}
