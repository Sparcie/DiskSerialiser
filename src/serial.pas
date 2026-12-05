{ Serial unit
RS-232 communication unit, supports transfer of data without any quarantee
that it will arrive. This is essentially just the physical layer in the OSI
sense of things. It is designed for asynchronous transfers.

The unit has a buffer to store data that is received and will use either
hardware flow control or software flow control (xon/xoff) Note if you use
software flow control you _must_ escape the xon/xoff characters to avoid
flow control issues. You will need your own escape protocol and implementation
the next layer up.

Software flow control only manages outgoing data, you'll have to monitor the buffer
level and send Xon/Xoff as needed. This is so you can choose when to apply it.

Only support for one connection at a time.
I only need one connection, it could be extended to support more}

Unit serial;

interface

const
   {base ports for COM1 and COM2}
   com1 = $3F8;
   com2 = $2F8;

   {IRQs for each port - for ISR}
   com1irq = 4;
   com2irq = 3;

   xon = $11;
   xoff = $13;

   {baud rate descriptions}
   bauddesc : array[1..8] of string[6] = ('115200','57600','38400','19200','9600','4800','2400','1200');

{ initialise the com port.
  baseport - port for the comport uart
  irq - the irq for the uart
  baud - the baud rate to be used - index into bauddesc and baudduv arrays
  bits - number of bits (range 5-8, usually 7 or 8)
  parity - 0 no parity 1 even 2 odd
  flowcontrol - 0 - none 1 - hardware false 2 - Xon/Xoff
  stopbits - false 1 stop bit, true 1.5 stop bits.

}
procedure openCom(baseport : word; irq, baud, bits, parity, flowcontrol : byte; stopbits : boolean);

{ shutdown the com port - removes ISR }
procedure closeCom;

{ utility function to see how many bytes are waiting in the buffer }
function recvSize: word;
procedure flushRecv;

{ Receive function - these block until the timeout. The return value indicates if the timeout was hit. }
function recvByte(var b : byte):boolean;
function recvChar(var c : char):boolean;
function recvBlock(p : pointer; size : word):boolean;

{ Send functions - these will respect the flow control and will block until
  the data is sent or timeout is reached - returns true on timeout}
function sendByte(b : byte):boolean;
function sendChar(c : char): boolean;
function sendBlock(p : pointer; size : word):boolean;			

implementation

uses dos; { for setting the ISR }

const
   {baudrate divisors}
   bauddiv : array[1..8] of integer = (1,2,3,6,12,24,48,96);

var
   buffer     : array[0..2047] of byte; {2k buffer to store received data}
   head, tail : word; { the locations in the buffer we are currently reading and writing to }
   comport    : word; { the base address of the port used }
   comirq     : byte; { the hardware irq used by the port }
   inited     : boolean; { true once the com port is open false otherwise }
   flowCon    : byte; {0 for none 1 for hardware and 2 for software }
   sending    : boolean; { true if we can send (state for flow control) }
   exitsave   : pointer;
   irqsave    : pointer;

procedure storeByte(b : byte); {stores a byte in the receive buffer and
  determines if we should send flow control to stop incomming data }
var
   bufsize : word;
begin
   if ((head = tail - 1) or ((head = 2047) and (tail=0))) then exit; { check if buffer is full }
   buffer[head] := b;
   inc(head);
   head := head mod 2048; {wrap if necessary}
end;

{ utility function to see how many bytes are waiting in the buffer }
function recvSize: word;
begin
   if not(inited) then exit;
   recvSize := head - tail;
   if tail > head then
      recvSize := head + (2048 - tail);   
end;

{empty the recv buffer}
procedure flushRecv;
begin
   tail := head;
   if flowCon = 1 then
      port[comport + 4] := port[comport + 4] or $02;
end;

{functions to help with determining timeouts - one gets the current counter }
function readPITCounter:word;
var
   h,l : byte;
begin
   port[$43] := 00; { initiate read }

   l:= port[$40];
   h:= port[$40];

   readPitCounter := (h shl 8) or l;
end;

procedure wait(t : word); {waits t pit counter ticks (~1199 per microsecond (1/1000))}
var
   s,e : word;
begin
   s:= readPitCounter;

   if (65535 - s) < t then
      e:= t - (65535 - s)
   else
      e:= s + t;
      
   while e < readPitCounter do ;
   
end;
		 
{ shutdown the com port - removes ISR }
procedure closeCom;
begin
   if not(inited) then exit;
   { turn off interrupts in the UART}
   port[comport +1] := 0;

   {turn off flow control and the line that allows interrupts to go to the pic }
   port[comport +4] := 0;

   {disable the interrupt at the PIC }
   port[$21] := port[$21] or (1 shl comirq);

   {restore the interrupt vector}
   setintvec(comirq + 8, irqsave);

   inited := false;
end;
			
{$F+ }

{interrupt service routine and exit proc }

procedure comisr; interrupt;
var
   iir	: byte; {storage for the iir register so we can process all the pending things from the UART}
   data	: byte; { input data }
begin
   { there is a port that tells us what the interrupt is for
     we need to check it and act accordingly }
   iir := port[ comport +2 ];
   while ((iir and $01) = 0) do
   begin
      if (iir = $6) then data := port[comport + 5]; {frame errors, overrun, etc}
      if (iir = $0) then data := port[comport + 6]; {modem status changed MSR }
      if (iir = $4) then { data ready to receive }
      begin
	 data := port[comport]; { read the incomming data }
	 { check the flow control type and act }
	 case flowCon of
	   2 : 
	       begin {software flow control }
		  {check for Xon/Xoff}
		  case data of
		    xon	 : sending := true;
		    xoff : sending := false;
		  else	  
		       storeByte( data );
		  end;
	       end;
	   1 : 
	       begin {hardware flow control }
		  storeByte( data );
		  if recvSize > 1536 then
		     port[comport + 4] := port[comport + 4] and not $02; {drop RTS so remote will stop transmitting}
	       end;
	   0 : {no flow control}
	      storeByte(data);
	 end;
      end;
      iir := port[ comport +2 ];
   end;

   {tell the pic the interrupt is done}
   port[$20] := $20;
end;

procedure newexitproc;
begin
   if inited then closecom;
   exitproc:= exitsave;
end;
{$F-}

{ initialise the com port.
  baseport - port for the comport uart
  irq - the irq for the uart
  baud - the baud rate to be used - index into bauddesc and baudduv arrays
  bits - number of bits (range 5-8, usually 7 or 8)
  parity - 0 no parity 1 even 2 odd
  flowcontrol - 0 - none 1 - hardware false 2 - Xon/Xoff
  stopbits - false 1 stop bit, true 1.5 stop bits.

}
procedure openCom(baseport : word; irq, baud, bits, parity, flowcontrol : byte; stopbits : boolean);
var
   lcr   : byte;
   dummy : byte;
   iir   :byte;
begin
   { save hardware information we'll need }
   comport := baseport;
   comirq := irq;
   flowcon := flowcontrol;
   sending := true;

   { check a UART is present - send some data to the scatchpad register and read it back}
   port[comport + 7] := $7E; {the byte is arbitrary }
   if port[comport+7] <> $7E then
   begin
      writeln(' UART not found!');
      halt(1);
   end;

   asm cli end;

   { set up the interrupt vector }
   getintvec( comirq + 8, irqsave); {the plus 8 translates the physical IRQ to where the vector will be called on the CPU}
   setintvec( comirq + 8, @comisr);

   {set up the baud rate in hardware}
   lcr := port[comport + 3];
   port[comport +3] := lcr or $80; {setting DLAB}

   {set baud}
   port[comport ] := lo(bauddiv[baud]);
   port[comport + 1] := hi(bauddiv[baud]);

   {turn off DLAB}
   port[comport + 3] := lcr;

   {calculate what the new LCR value will be based on settings }
   lcr := 0;

   { set the number of bits}
   if bits = 7 then
      lcr := lcr or $2
   else
      lcr := lcr or $3;

   { set stop bits (1 or 1.5) }
   if stopbits then
      lcr := lcr or $4;

   {set parity}
   case parity of
     1 : lcr := lcr or $18;
     2 : lcr := lcr or $8;
   end;

   {write new LCR}
   port[comport + 3] := lcr;

   { read iir and reset the uart interrupt}
   iir := port[comport +2];
   dummy := port[comport];
   dummy := port[comport + 5];
   dummy := port[comport + 6];

   { enable the interrupt on the PIC }
   port[$21] := port[$21] and not(1 shl comirq);

   { tell the UART to send interrupts}
   port[comport + 1] := 1;

   { set the MCR to allow interrupts to reach the PIC and raise DTR and RTS }
   port[comport + 4] := $0B;

   asm sti end;
   
   inited := true;
end;

{ Receive function - these block until the timeout. The return value indicates if the timeout was hit.
  You can always check if there is data in the buffer rather than waiting for the timeout.}
function recvByte(var b : byte):boolean;
var timeout : word;
begin
   if not(inited) then exit;
   timeout := $2000; {timeout 1s}
   recvByte := false;

   {wait for either the timeout or a byte to be ready}
   while ((timeout > 0) and (recvSize=0)) do
   begin
      dec(timeout);
      wait(600);
   end;

   if timeout = 0 then
   begin
      recvByte := true;
      exit;
   end;

   { get the byte and move the tail index}
   b := buffer[tail];
   inc(tail);
   tail := tail mod 2048;

   {check the flow control an raise RTS for remote host}
   if (flowCon = 1) and (recvSize < 512) then
      port[comport + 4] := port[comport + 4] or $02;

end;

function recvChar(var c : char):boolean;
var b : byte;
   t  : boolean;
begin
   recvChar := recvByte(b);
   c := char(b);
end;

function recvBlock(p: pointer; size : word):boolean;
var
   t   : boolean;
   b   : byte;
   s,o : word;
   c   : word;
begin
   s := seg(p^);
   o := ofs(p^);
   c := 0;
   t := false;

   while ((c<size) and not(t)) do
   begin
      t := recvByte(b);
      mem[s:o+c] := b;
      inc(c);      
   end;

   recvBlock:= t;
end;

{ Send functions - these will respect the flow control and will block until
  the data is sent or timeout is reached - returns true on timeout }
function sendByte(b : byte):boolean;
var timeout : word;
begin
   sendByte:=false;
   if not(inited) then exit;
   timeout := 4000; {timeout 2s }
   {do flow control checks note None does no checking }
   case flowCon of
     1 : while ((timeout>0) and (port[comport + 6] and $10 = 0)) do
	 begin
	    dec(timeout);
	    wait(600);
	 end;
     2 : while (not(sending) and (timeout>0)) do
	 begin
	    dec(timeout);
	    wait(600);
	 end;
   end;
   { return with a timeout signal if needed }
   if timeout = 0 then
   begin
      sendByte:=true;
      exit;
   end;

   { check the UART transmitter is ready }
   timeout := $FFFF;
   while ((timeout>0) and (port[comport + 5] and $20 = 0)) do
   begin
      dec(timeout);
   end;
   { return with a timeout signal if needed }
   if timeout = 0 then
   begin
      sendByte:=true;
      exit;
   end;

   { after all that send the data to the UART }
   port[comport] := b;
end;

function sendChar(c : char):boolean;
begin
   sendChar := sendByte(ord(c));
end;

function sendBlock(p : pointer; size : word):boolean;
var
   t   : boolean;
   s,o : word;
   c   : word;
begin
   t:= false;
   s := seg(p^);
   o := ofs(p^);
   c := 0;

   while ((c<size) and not(t)) do
   begin
      t := sendByte(mem[s:o+c]);
      inc(c);
   end;
   
   sendBlock := t;
end;


begin
   inited := false;
   head := 0;
   tail := 0;
   exitsave := exitproc;
   exitproc := @newexitproc;
end.

