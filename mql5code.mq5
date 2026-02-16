//+------------------------------------------------------------------+
//|                                           CandleFollowStrategy.mq5 |
//|                                  Copyright 2026, Your Name        |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026"
#property link      "https://www.mql5.com"
#property version   "2.00"
#property strict

#include <Trade\Trade.mqh>

//--- Trading Mode Enumeration
enum ENUM_TRADE_MODE
{
   MODE_NORMAL = 0,           // Normal: Buy on Bull, Sell on Bear
   MODE_REVERSE = 1,          // Reverse: Sell on Bull, Buy on Bear
   MODE_AVG_CONTINUOUS = 2    // Average Continuous: Counter-trend based on avg consecutive candles
};

//--- Input Parameters
input group "=== Trading Mode ==="
input ENUM_TRADE_MODE InpTradingMode = MODE_NORMAL;  // Trading Mode

input group "=== Trade Settings ==="
input double InpLotSize = 0.1;                    // Lot Size
input int    InpMagicNumber = 123456;             // Magic Number
input int    InpCandlesToWait = 1;                // Candles to Wait Before Closing (0 = close on same candle close)

input group "=== Average Continuous Candles Settings ==="
input int    InpAvgLookbackBars = 100;            // Lookback Bars for Average Calculation
input bool   InpUseRoundedAverage = true;         // Use Rounded Average (true) or Exact (false)

input group "=== Session Settings ==="
input bool   InpUseSession = true;                // Use Trading Session
input int    InpSessionStartHour = 0;             // Session Start Hour (0-23)
input int    InpSessionStartMinute = 0;           // Session Start Minute (0-59)
input int    InpSessionEndHour = 23;              // Session End Hour (0-23)
input int    InpSessionEndMinute = 59;            // Session End Minute (0-59)

input group "=== Expiry Lock Settings ==="
input bool   InpUseExpiryLock = false;            // Use Expiry Lock
input int    InpExpiryYear = 2027;                // Expiry Year
input int    InpExpiryMonth = 12;                 // Expiry Month (1-12)
input int    InpExpiryDay = 31;                   // Expiry Day (1-31)

//--- Global Variables
CTrade trade;
datetime lastBarTime = 0;
datetime positionOpenBarTime = 0;
bool hasOpenPosition = false;
ulong currentPositionTicket = 0;

// Average continuous candles variables
double avgBullCandlesInRow = 0;
double avgBearCandlesInRow = 0;
int currentConsecutiveBulls = 0;
int currentConsecutiveBears = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   //--- Set trade parameters
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(0);
   trade.SetTypeFilling(ORDER_FILLING_FOK);
   trade.SetAsyncMode(false);
   
   //--- Check expiry lock
   if(InpUseExpiryLock)
   {
      datetime expiryDate = StringToTime(StringFormat("%04d.%02d.%02d 23:59:59", 
                                         InpExpiryYear, InpExpiryMonth, InpExpiryDay));
      if(TimeCurrent() > expiryDate)
      {
         Alert("EA has EXPIRED! Expiry date: ", TimeToString(expiryDate, TIME_DATE));
         Print("EA has EXPIRED! Expiry date: ", TimeToString(expiryDate, TIME_DATE));
         return(INIT_FAILED);
      }
      else
      {
         Print("EA will expire on: ", TimeToString(expiryDate, TIME_DATE));
      }
   }
   
   //--- Validate inputs
   if(InpLotSize <= 0)
   {
      Alert("Invalid Lot Size! Must be greater than 0");
      return(INIT_FAILED);
   }
   
   if(InpCandlesToWait < 0)
   {
      Alert("Candles to wait cannot be negative!");
      return(INIT_FAILED);
   }
   
   if(InpSessionStartHour < 0 || InpSessionStartHour > 23 || 
      InpSessionEndHour < 0 || InpSessionEndHour > 23)
   {
      Alert("Invalid session hours! Must be between 0-23");
      return(INIT_FAILED);
   }
   
   if(InpSessionStartMinute < 0 || InpSessionStartMinute > 59 || 
      InpSessionEndMinute < 0 || InpSessionEndMinute > 59)
   {
      Alert("Invalid session minutes! Must be between 0-59");
      return(INIT_FAILED);
   }
   
   if(InpTradingMode == MODE_AVG_CONTINUOUS && InpAvgLookbackBars < 10)
   {
      Alert("Lookback bars too small! Minimum 10 bars required for average calculation");
      return(INIT_FAILED);
   }
   
   //--- Get initial bar time
   lastBarTime = iTime(_Symbol, PERIOD_CURRENT, 0);
   
   //--- Calculate initial averages if using MODE_AVG_CONTINUOUS
   if(InpTradingMode == MODE_AVG_CONTINUOUS)
   {
      CalculateAverageContinuousCandles();
      Print("Average Bull Candles in Row: ", avgBullCandlesInRow);
      Print("Average Bear Candles in Row: ", avgBearCandlesInRow);
   }
   
   Print("========================================");
   Print("CandleFollowStrategy EA Initialized");
   Print("Symbol: ", _Symbol);
   Print("Period: ", EnumToString(PERIOD_CURRENT));
   Print("Lot Size: ", InpLotSize);
   Print("Candles to Wait: ", InpCandlesToWait);
   Print("Trading Mode: ", EnumToString(InpTradingMode));
   Print("Session Active: ", InpUseSession);
   if(InpUseSession)
   {
      Print("Session Time: ", StringFormat("%02d:%02d - %02d:%02d", 
            InpSessionStartHour, InpSessionStartMinute, 
            InpSessionEndHour, InpSessionEndMinute));
   }
   Print("========================================");
   
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   Print("EA Removed. Reason code: ", reason);
   
   string reasonText = "";
   switch(reason)
   {
      case REASON_PROGRAM:     reasonText = "Program stopped"; break;
      case REASON_REMOVE:      reasonText = "Manually removed"; break;
      case REASON_RECOMPILE:   reasonText = "Recompiled"; break;
      case REASON_CHARTCHANGE: reasonText = "Chart changed"; break;
      case REASON_CHARTCLOSE:  reasonText = "Chart closed"; break;
      case REASON_PARAMETERS:  reasonText = "Parameters changed"; break;
      case REASON_ACCOUNT:     reasonText = "Account changed"; break;
      case REASON_TEMPLATE:    reasonText = "Template changed"; break;
      case REASON_INITFAILED:  reasonText = "Initialization failed"; break;
      case REASON_CLOSE:       reasonText = "Terminal closed"; break;
      default:                 reasonText = "Unknown reason";
   }
   
   Print("Reason: ", reasonText);
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   //--- Check expiry lock on every tick
   if(InpUseExpiryLock && IsExpired())
   {
      CloseAllPositions();
      Comment("EA EXPIRED - No trading allowed");
      return;
   }
   
   //--- Check if new bar formed
   if(!IsNewBar())
      return;
   
   //--- Check trading session
   if(InpUseSession && !IsWithinSession())
   {
      if(hasOpenPosition)
      {
         Print("Outside trading session - closing positions");
         CloseAllPositions();
      }
      Comment("Outside Trading Session");
      return;
   }
   
   //--- Update position status
   UpdatePositionStatus();
   
   //--- If we have an open position, check if it's time to close
   if(hasOpenPosition)
   {
      int barsPassedSinceOpen = Bars(_Symbol, PERIOD_CURRENT, positionOpenBarTime, TimeCurrent());
      int candlesWaited = barsPassedSinceOpen - 1;
      
      if(candlesWaited >= InpCandlesToWait)
      {
         Print("Time to close position. Candles waited: ", candlesWaited);
         CloseAllPositions();
      }
      
      return; // Don't open new position if we already have one
   }
   
   //--- Process trading based on selected mode
   switch(InpTradingMode)
   {
      case MODE_NORMAL:
         ProcessNormalMode();
         break;
         
      case MODE_REVERSE:
         ProcessReverseMode();
         break;
         
      case MODE_AVG_CONTINUOUS:
         ProcessAvgContinuousMode();
         break;
   }
}

//+------------------------------------------------------------------+
//| Process Normal Trading Mode                                       |
//+------------------------------------------------------------------+
void ProcessNormalMode()
{
   double prevOpen = iOpen(_Symbol, PERIOD_CURRENT, 1);
   double prevClose = iClose(_Symbol, PERIOD_CURRENT, 1);
   
   if(prevOpen == 0 || prevClose == 0)
   {
      Print("ERROR: Cannot get previous candle data");
      return;
   }
   
   if(prevClose > prevOpen) // Bullish candle
   {
      Print("[NORMAL MODE] Previous candle BULLISH - Opening BUY position");
      OpenBuyPosition();
   }
   else if(prevClose < prevOpen) // Bearish candle
   {
      Print("[NORMAL MODE] Previous candle BEARISH - Opening SELL position");
      OpenSellPosition();
   }
   else
   {
      Print("[NORMAL MODE] Previous candle is DOJI - No trade");
   }
}

//+------------------------------------------------------------------+
//| Process Reverse Trading Mode                                      |
//+------------------------------------------------------------------+
void ProcessReverseMode()
{
   double prevOpen = iOpen(_Symbol, PERIOD_CURRENT, 1);
   double prevClose = iClose(_Symbol, PERIOD_CURRENT, 1);
   
   if(prevOpen == 0 || prevClose == 0)
   {
      Print("ERROR: Cannot get previous candle data");
      return;
   }
   
   if(prevClose > prevOpen) // Bullish candle - SELL in reverse mode
   {
      Print("[REVERSE MODE] Previous candle BULLISH - Opening SELL position (REVERSED)");
      OpenSellPosition();
   }
   else if(prevClose < prevOpen) // Bearish candle - BUY in reverse mode
   {
      Print("[REVERSE MODE] Previous candle BEARISH - Opening BUY position (REVERSED)");
      OpenBuyPosition();
   }
   else
   {
      Print("[REVERSE MODE] Previous candle is DOJI - No trade");
   }
}

//+------------------------------------------------------------------+
//| Process Average Continuous Candles Mode                           |
//+------------------------------------------------------------------+
void ProcessAvgContinuousMode()
{
   //--- Recalculate averages periodically (every new bar)
   CalculateAverageContinuousCandles();
   
   //--- Count current consecutive candles
   CountCurrentConsecutiveCandles();
   
   int triggerBulls = InpUseRoundedAverage ? (int)MathRound(avgBullCandlesInRow) : (int)MathFloor(avgBullCandlesInRow);
   int triggerBears = InpUseRoundedAverage ? (int)MathRound(avgBearCandlesInRow) : (int)MathFloor(avgBearCandlesInRow);
   
   Print("[AVG CONTINUOUS MODE] Current Bulls: ", currentConsecutiveBulls, 
         " | Trigger: ", triggerBulls, 
         " | Current Bears: ", currentConsecutiveBears, 
         " | Trigger: ", triggerBears);
   
   //--- Check if we hit the average threshold
   if(currentConsecutiveBulls >= triggerBulls && triggerBulls > 0)
   {
      Print("[AVG CONTINUOUS MODE] ", currentConsecutiveBulls, " consecutive BULL candles reached average (", 
            triggerBulls, ") - Opening SELL position (Counter-trend)");
      OpenSellPosition();
   }
   else if(currentConsecutiveBears >= triggerBears && triggerBears > 0)
   {
      Print("[AVG CONTINUOUS MODE] ", currentConsecutiveBears, " consecutive BEAR candles reached average (", 
            triggerBears, ") - Opening BUY position (Counter-trend)");
      OpenBuyPosition();
   }
}

//+------------------------------------------------------------------+
//| Calculate Average Continuous Candles                              |
//+------------------------------------------------------------------+
void CalculateAverageContinuousCandles()
{
   int totalBullSequences = 0;
   int totalBearSequences = 0;
   int sumBullCandles = 0;
   int sumBearCandles = 0;
   
   int consecutiveBulls = 0;
   int consecutiveBears = 0;
   
   //--- Loop through historical bars
   for(int i = 1; i <= InpAvgLookbackBars; i++)
   {
      double open = iOpen(_Symbol, PERIOD_CURRENT, i);
      double close = iClose(_Symbol, PERIOD_CURRENT, i);
      
      if(open == 0 || close == 0)
         continue;
      
      if(close > open) // Bullish candle
      {
         consecutiveBulls++;
         
         // If we were counting bears, record the sequence
         if(consecutiveBears > 0)
         {
            totalBearSequences++;
            sumBearCandles += consecutiveBears;
            consecutiveBears = 0;
         }
      }
      else if(close < open) // Bearish candle
      {
         consecutiveBears++;
         
         // If we were counting bulls, record the sequence
         if(consecutiveBulls > 0)
         {
            totalBullSequences++;
            sumBullCandles += consecutiveBulls;
            consecutiveBulls = 0;
         }
      }
      else // Doji - reset both
      {
         if(consecutiveBulls > 0)
         {
            totalBullSequences++;
            sumBullCandles += consecutiveBulls;
            consecutiveBulls = 0;
         }
         if(consecutiveBears > 0)
         {
            totalBearSequences++;
            sumBearCandles += consecutiveBears;
            consecutiveBears = 0;
         }
      }
   }
   
   //--- Record last sequence if exists
   if(consecutiveBulls > 0)
   {
      totalBullSequences++;
      sumBullCandles += consecutiveBulls;
   }
   if(consecutiveBears > 0)
   {
      totalBearSequences++;
      sumBearCandles += consecutiveBears;
   }
   
   //--- Calculate averages
   avgBullCandlesInRow = (totalBullSequences > 0) ? (double)sumBullCandles / totalBullSequences : 1.0;
   avgBearCandlesInRow = (totalBearSequences > 0) ? (double)sumBearCandles / totalBearSequences : 1.0;
   
   //--- Ensure minimum of 1
   if(avgBullCandlesInRow < 1.0) avgBullCandlesInRow = 1.0;
   if(avgBearCandlesInRow < 1.0) avgBearCandlesInRow = 1.0;
}

//+------------------------------------------------------------------+
//| Count Current Consecutive Candles                                 |
//+------------------------------------------------------------------+
void CountCurrentConsecutiveCandles()
{
   currentConsecutiveBulls = 0;
   currentConsecutiveBears = 0;
   
   //--- Count from most recent closed candle backwards
   for(int i = 1; i <= 100; i++) // Max 100 bars to check
   {
      double open = iOpen(_Symbol, PERIOD_CURRENT, i);
      double close = iClose(_Symbol, PERIOD_CURRENT, i);
      
      if(open == 0 || close == 0)
         break;
      
      if(close > open) // Bullish
      {
         if(currentConsecutiveBears > 0)
            break; // Stop counting if we hit opposite type
         currentConsecutiveBulls++;
      }
      else if(close < open) // Bearish
      {
         if(currentConsecutiveBulls > 0)
            break; // Stop counting if we hit opposite type
         currentConsecutiveBears++;
      }
      else // Doji
      {
         break; // Stop on doji
      }
   }
}

//+------------------------------------------------------------------+
//| Check if new bar formed                                          |
//+------------------------------------------------------------------+
bool IsNewBar()
{
   datetime currentBarTime = iTime(_Symbol, PERIOD_CURRENT, 0);
   
   if(currentBarTime != lastBarTime)
   {
      lastBarTime = currentBarTime;
      Print("New Bar Formed at: ", TimeToString(currentBarTime, TIME_DATE|TIME_MINUTES));
      return true;
   }
   
   return false;
}

//+------------------------------------------------------------------+
//| Check if within trading session                                  |
//+------------------------------------------------------------------+
bool IsWithinSession()
{
   MqlDateTime currentTime;
   TimeToStruct(TimeCurrent(), currentTime);
   
   int currentMinutes = currentTime.hour * 60 + currentTime.min;
   int startMinutes = InpSessionStartHour * 60 + InpSessionStartMinute;
   int endMinutes = InpSessionEndHour * 60 + InpSessionEndMinute;
   
   bool withinSession = false;
   
   if(startMinutes <= endMinutes)
   {
      withinSession = (currentMinutes >= startMinutes && currentMinutes <= endMinutes);
   }
   else
   {
      withinSession = (currentMinutes >= startMinutes || currentMinutes <= endMinutes);
   }
   
   return withinSession;
}

//+------------------------------------------------------------------+
//| Check if EA has expired                                          |
//+------------------------------------------------------------------+
bool IsExpired()
{
   datetime expiryDate = StringToTime(StringFormat("%04d.%02d.%02d 23:59:59", 
                                      InpExpiryYear, InpExpiryMonth, InpExpiryDay));
   return (TimeCurrent() > expiryDate);
}

//+------------------------------------------------------------------+
//| Update position status                                            |
//+------------------------------------------------------------------+
void UpdatePositionStatus()
{
   hasOpenPosition = false;
   currentPositionTicket = 0;
   
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0)
      {
         if(PositionGetString(POSITION_SYMBOL) == _Symbol && 
            PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         {
            hasOpenPosition = true;
            currentPositionTicket = ticket;
            break;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Open Buy Position                                                 |
//+------------------------------------------------------------------+
void OpenBuyPosition()
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   
   if(ask == 0)
   {
      Print("ERROR: Cannot get ASK price");
      return;
   }
   
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   
   double lot = InpLotSize;
   lot = MathFloor(lot / lotStep) * lotStep;
   lot = MathMax(lot, minLot);
   lot = MathMin(lot, maxLot);
   
   Print("Opening BUY: Price=", ask, " Lot=", lot);
   
   if(trade.Buy(lot, _Symbol, ask, 0, 0, "CandleFollow BUY"))
   {
      Print("BUY order SUCCESS! Ticket: ", trade.ResultOrder());
      hasOpenPosition = true;
      positionOpenBarTime = iTime(_Symbol, PERIOD_CURRENT, 0);
      currentPositionTicket = trade.ResultOrder();
   }
   else
   {
      Print("BUY order FAILED! Error: ", trade.ResultRetcodeDescription());
   }
}

//+------------------------------------------------------------------+
//| Open Sell Position                                                |
//+------------------------------------------------------------------+
void OpenSellPosition()
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   
   if(bid == 0)
   {
      Print("ERROR: Cannot get BID price");
      return;
   }
   
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   
   double lot = InpLotSize;
   lot = MathFloor(lot / lotStep) * lotStep;
   lot = MathMax(lot, minLot);
   lot = MathMin(lot, maxLot);
   
   Print("Opening SELL: Price=", bid, " Lot=", lot);
   
   if(trade.Sell(lot, _Symbol, bid, 0, 0, "CandleFollow SELL"))
   {
      Print("SELL order SUCCESS! Ticket: ", trade.ResultOrder());
      hasOpenPosition = true;
      positionOpenBarTime = iTime(_Symbol, PERIOD_CURRENT, 0);
      currentPositionTicket = trade.ResultOrder();
   }
   else
   {
      Print("SELL order FAILED! Error: ", trade.ResultRetcodeDescription());
   }
}

//+------------------------------------------------------------------+
//| Close All Positions                                               |
//+------------------------------------------------------------------+
void CloseAllPositions()
{
   int totalPositions = PositionsTotal();
   
   for(int i = totalPositions - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      
      if(ticket > 0)
      {
         if(PositionGetString(POSITION_SYMBOL) == _Symbol && 
            PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         {
            Print("Closing position ticket: ", ticket);
            
            if(trade.PositionClose(ticket))
            {
               Print("Position CLOSED successfully. Ticket: ", ticket);
               hasOpenPosition = false;
               currentPositionTicket = 0;
               positionOpenBarTime = 0;
            }
            else
            {
               Print("Failed to close position. Error: ", trade.ResultRetcodeDescription());
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
