// IM 通道的通道无关契约：适配器只管把各平台的消息投影成这里的形状、把引擎给的文本发出去
export interface InboundMessage {
  chatId: string;
  chatType: "p2p" | "group";
  senderId: string;
  senderName?: string;
  messageId: string;
  text: string;
  // 平台消息类型（text / image / post…）；适配器只送文字时可省，非文字由引擎回「暂不支持」
  type?: string;
}

export interface ImCapabilities {
  // 能否原地更新已发出的消息；不能时引擎只发开场那一条状态，不做过程更新
  editMessage: boolean;
  // 单条消息的文本上限（UTF-8 字节），最终答复按它截断
  maxTextBytes: number;
  group: boolean;
}

export type ChannelState = "unconfigured" | "connecting" | "online" | "error";

export interface ChannelStateView {
  state: ChannelState;
  detail?: string;
  ownerId?: string;
  ownerName?: string;
  botName?: string;
}

export interface ChannelStatus extends ChannelStateView {
  id: string;
  label: string;
}

export interface StatusHandle {
  update(text: string): Promise<void>;
  close(finalText: string): Promise<void>;
}

export interface PromptOptionView {
  id: string;
  label: string;
}

// 发给 IM 的待应答请求：只带渲染要用的字段，怎么应答由引擎按 requestId 决定
export interface PromptView {
  kind: "approval" | "question";
  title: string;
  detail?: string;
  options: PromptOptionView[];
}

export interface ImAdapter {
  readonly id: string;
  readonly label: string;
  readonly capabilities: ImCapabilities;
  status(): ChannelStateView;
  start(onInbound: (message: InboundMessage) => void): Promise<void>;
  stop(): Promise<void>;
  postStatus(chatId: string, text: string): Promise<StatusHandle>;
  postAnswer(chatId: string, text: string): Promise<void>;
  postPrompt(chatId: string, prompt: PromptView): Promise<void>;
  postNotice(chatId: string, text: string): Promise<void>;
}

export interface BindingRecord {
  channel: string;
  chatId: string;
  conversationId: string;
  boundAt: string;
}

export interface PairTicket {
  code: string;
  expiresAt: number;
}
