clc; clear; close all;

%% ================= 0) 参数打包到结构体 P（关键：避免子函数访问不到变量） =================
P = struct();

% 系统参数
P.M1=10; P.D1=1.0; P.Tt1=0.3; P.Tg1=0.1; P.R1=0.5; P.beta1=21;

P.A=[-P.D1/P.M1,       1/P.M1,       0,      0;
      0,         -1/P.Tt1,   1/P.Tt1,  0;
     -1/(P.Tg1*P.R1), 0,     -1/P.Tg1, 0;
      P.beta1,        0,      0,      0];

P.B=[0;0;1/P.Tg1;0];
P.C=[P.beta1, 0, 0, 0;
     0, 0, 0, 1];

P.F=[-1/P.M1, 0, 0, 0;
      0,0,0,0;
      0,0,0,0;
      0,0,0,0];

P.K=[0.0013 0.0245];

P.Omega= [1.6655 0.0049 0.0179 0.1256;
          0.0049 0.5780 0.0192 0.0184;
          0.0179 0.0192 0.4282 0.1114;
          0.1256 0.0184 0.1114 0.4741];

% 时滞与时间
P.bar_eta=0.04;
P.v=4;
P.tau = @(t)(P.bar_eta/2)*(sin(2*(1+P.v)/P.bar_eta*t)+1);
P.d=0.05;

P.h=0.01;
P.ta = 0:P.h:0;  P.Ta = length(P.ta);
P.tb = 0:P.h:50;   P.Tb = length(P.tb);
P.t  = [P.ta P.tb];
P.T  = length(P.t);

P.idx_tb = P.Ta : (P.Ta + P.Tb - 1);   % 与 tb 等长

% 初值
P.X0 = 0.01*[5;4;-4.5;-1];

%% ================= 1) 生成攻击区间（一次生成，三工况共用） =================
P.num_attacks = 8;
P.attack_duration = 100;   % 1s（100步）
P.gap = 150;               % 1.5s（150步）
P.max_trials = 5000;

p_min = P.Ta + 1;
p_max = P.T - P.attack_duration - 1;

attack_start = zeros(P.num_attacks,1);
attack_end   = zeros(P.num_attacks,1);

k = 1; trial = 0;
while k <= P.num_attacks && trial < P.max_trials
    trial = trial + 1;
    s0 = randi([p_min, p_max]);
    e0 = s0 + P.attack_duration;

    ok = true;
    for j = 1:k-1
        if ~(e0 + P.gap < attack_start(j) || s0 > attack_end(j) + P.gap)
            ok = false; break;
        end
    end

    if ok
        attack_start(k) = s0;
        attack_end(k)   = e0;
        k = k + 1;
    end
end
if k <= P.num_attacks
    error('攻击区间生成失败：attack_duration/gap/num_attacks 太大，塞不进 0~50s。');
end

[attack_start, idx] = sort(attack_start);
attack_end = attack_end(idx);

P.attack_start = attack_start;
P.attack_end   = attack_end;
P.attack_t_start = (P.attack_start - P.Ta) * P.h;
P.attack_t_end   = (P.attack_end   - P.Ta) * P.h;

disp('attack interval in seconds:');
disp([P.attack_t_start, P.attack_t_end]);

%% ================= 2) 固定每段攻击常值（一次生成，三工况共用） =================
P.attack_factor_u = 0.15;             % 你可调大/调小
P.a_u_piece = P.attack_factor_u * randn(P.num_attacks,1);

%% ================= 3) 三工况仿真 =================
% Case0: no attack
[Xc0, info0] = run_case(P, 0, 0);

% Case1: attack, no compensation
[Xc1, info1] = run_case(P, 1, 0);

% Case2: attack, honeypot-gated compensation (A-version)
[Xc2, info2] = run_case(P, 1, 1);

% 获取事件触发时刻
Tk = info0.Tk;  % Case0
Tk1 = info1.Tk; % Case1
Tk2 = info2.Tk; % Case2

% 获取动态阈值
epsilon_t0 = info0.epsilon_t(1:length(P.tb));  % 截取或补充为相同长度
epsilon_t1 = info1.epsilon_t(1:length(P.tb));  % 截取或补充为相同长度
epsilon_t2 = info2.epsilon_t(1:length(P.tb));  % 截取或补充为相同长度


figure;

% 绘制 Case 0 的触发间隔
stem([0; Tk(2:end,1)] * P.h, [0; (Tk(2:end,1) - Tk(1:end-1,1))] * P.h, 'LineWidth', 1.6, 'Color', [0, 0, 1]);  % 蓝色
hold on;

% 绘制 Case 1 的触发间隔
stem([0; Tk1(2:end,1)] * P.h, [0; (Tk1(2:end,1) - Tk1(1:end-1,1))] * P.h, 'LineWidth', 1.6, 'Color', [1, 0, 0]);  % 红色

% 绘制 Case 2 的触发间隔
stem([0; Tk2(2:end,1)] * P.h, [0; (Tk2(2:end,1) - Tk2(1:end-1,1))] * P.h, 'LineWidth', 1.6, 'Color', [0, 1, 0]);  % 绿色

% 图形的调整
xlabel('time(s)', 'Interpreter', 'tex');
ylabel('Triggered intervals', 'Interpreter', 'tex');
title('Event Triggering Intervals', 'Interpreter', 'tex');
xlim([0 50]); % 缩小 x 轴范围
grid on;

% 添加图例
legend('No attack', 'With attack', 'With compensation', 'Location', 'northeast');


% 动态阈值图：三个工况
figure;
subplot(3,1,1); 
plot(P.tb, epsilon_t0, 'b-', 'LineWidth', 1.6); 
xlabel('time(s)', 'Interpreter', 'tex');  % 使用 tex 解释器
ylabel('$\varepsilon(t)$', 'Interpreter', 'latex');  % 使用 LaTeX 解释器
title('Dynamic Threshold $\varepsilon(t)$ (No attack)', 'Interpreter', 'latex');  % 修改标题
grid on;

subplot(3,1,2); 
plot(P.tb, epsilon_t1, 'r-', 'LineWidth', 1.6); 
xlabel('time(s)', 'Interpreter', 'tex');  % 使用 tex 解释器
ylabel('$\varepsilon(t)$', 'Interpreter', 'latex');  % 使用 LaTeX 解释器
title('Dynamic Threshold $\varepsilon(t)$ (With attack)', 'Interpreter', 'latex');  % 修改标题
grid on;

subplot(3,1,3); 
plot(P.tb, epsilon_t2, 'g-', 'LineWidth', 1.6); 
xlabel('time(s)', 'Interpreter', 'tex');  % 使用 tex 解释器
ylabel('$\varepsilon(t)$', 'Interpreter', 'latex');  % 使用 LaTeX 解释器
title('Dynamic Threshold $\varepsilon(t)$ (With compensation)', 'Interpreter', 'latex');  % 修改标题
grid on;

%% ================= 4) 画图：对比 + 补偿效果 =================
% 修改 add_attack_bg 函数中的颜色设置
add_attack_bg = @(yl) ...
    arrayfun(@(kk) ...
        uistack( patch([P.attack_t_start(kk) P.attack_t_end(kk) P.attack_t_end(kk) P.attack_t_start(kk)], ...
                      [yl(1) yl(1) yl(2) yl(2)], [1, 0.5, 0.5], ...  % 红色/粉色阴影
                      'FaceAlpha', 0.3, 'EdgeColor', 'none'), 'bottom'), ...
        1:length(P.attack_t_start));



% 没有攻击的系统状态图
figure; hold on;
h1 = plot(P.tb, Xc0(1, P.idx_tb), 'LineWidth', 2, 'Color', [1, 0, 0], 'LineStyle', '-');  
h2 = plot(P.tb, Xc0(2, P.idx_tb), 'LineWidth', 2, 'Color', [0, 1, 0], 'LineStyle', '-'); 
h3 = plot(P.tb, Xc0(3, P.idx_tb), 'LineWidth', 2, 'Color', [0, 0, 1], 'LineStyle', '-'); 
h4 = plot(P.tb, Xc0(4, P.idx_tb), 'LineWidth', 2, 'Color', [1, 0, 0.5], 'LineStyle', '-');  
grid on; 
yl = ylim; 
xlabel('time(s)', 'Interpreter', 'tex');  % 修改为 tex 格式
ylabel('System state trajectory', 'Interpreter','tex');

legend([h1, h2, h3, h4], ...
    {'$$\Delta f(t)$$', '$$\Delta X_{g}(t)$$', '$$\Delta P_{g}(t)$$', '$$\int ACE(t)$$'}, ...
    'Interpreter', 'latex', 'Location', 'northeast');

title('System State Comparison (No Attack)', 'Interpreter', 'tex');  % 修改标题
box on;

% 有攻击的系统状态图
figure; hold on;
h1 = plot(P.tb, Xc1(1, P.idx_tb), 'LineWidth', 2, 'Color', [1, 0, 0], 'LineStyle', '-');  
h2 = plot(P.tb, Xc1(2, P.idx_tb), 'LineWidth', 2, 'Color', [0, 1, 0], 'LineStyle', '-'); 
h3 = plot(P.tb, Xc1(3, P.idx_tb), 'LineWidth', 2, 'Color', [0, 0, 1], 'LineStyle', '-'); 
h4 = plot(P.tb, Xc1(4, P.idx_tb), 'LineWidth', 2, 'Color', [1, 0, 0.5], 'LineStyle', '-');  
grid on; 
yl = ylim; 
add_attack_bg(yl);
xlabel('time(s)', 'Interpreter', 'tex');  % 修改为 tex 格式
ylabel('System state trajectory', 'Interpreter','tex');

legend([h1, h2, h3, h4], ...
    {'$$\Delta f(t)$$', '$$\Delta X_{g}(t)$$', '$$\Delta P_{g}(t)$$', '$$\int ACE(t)$$'}, ...
    'Interpreter', 'latex', 'Location', 'northeast');

title('System State Comparison (With Attack)', 'Interpreter', 'tex');  % 修改标题
box on;


% (1) Δf 对比
figure; hold on;
h1 = plot(P.tb, Xc0(1, P.idx_tb), 'LineWidth', 2, 'Color', [1, 0, 0], 'LineStyle', '-');  % 蓝色 实线
h2 = plot(P.tb, Xc1(1, P.idx_tb), 'LineWidth', 2, 'Color', [0, 1 ,0.0 ], 'LineStyle', '--');  % 红色 虚线
h3 = plot(P.tb, Xc2(1, P.idx_tb), 'LineWidth', 2, 'Color', [0.00, 0, 1], 'LineStyle', ':');  % 绿色 点线
grid on; yl = ylim; add_attack_bg(yl);
xlabel('$t$', 'Interpreter', 'latex'); ylabel('$\Delta f(t)$', 'Interpreter', 'latex');
legend([h1, h2, h3], {'No attack', 'FDI (no comp.)', 'FDI + honeypot-gated comp.'}, 'Location', 'best');
title('Frequency deviation comparison', 'Interpreter', 'latex');
box on;
% (2) ∫ACE 对比（第4维）
figure; hold on;
h1 = plot(P.tb, Xc0(4, P.idx_tb), 'LineWidth', 2, 'Color', [1, 0, 0], 'LineStyle', '-');  % 蓝色 实线
h2 = plot(P.tb, Xc1(4, P.idx_tb), 'LineWidth', 2, 'Color', [0, 1 ,0.0 ], 'LineStyle', '--');  % 红色 虚线
h3 = plot(P.tb, Xc2(4, P.idx_tb), 'LineWidth', 2, 'Color', [0.00, 0, 1], 'LineStyle', ':');  % 绿色 点线
grid on; yl = ylim; add_attack_bg(yl);
xlabel('$t$', 'Interpreter', 'latex'); ylabel('$\int ACE(t)$', 'Interpreter', 'latex');
legend([h1, h2, h3], {'No attack', 'FDI (no comp.)', 'FDI + honeypot-gated comp.'}, 'Location', 'best');
title('Integral ACE comparison', 'Interpreter', 'latex');
box on;
% (3) Attack / estimate / residual 图（展示攻击信号、估计信号和残差）
figure; hold on;
h1 = plot(P.tb, info2.a_u(P.idx_tb), 'LineWidth', 1.5, 'Color', [0, 0, 1]);  % 蓝色（攻击信号）
h2 = plot(P.tb, info2.ahat(P.idx_tb), 'LineWidth', 1.5, 'Color', [1, 0, 0]);  % 红色（估计信号）
h3 = plot(P.tb, (info2.a_u(P.idx_tb) - info2.ahat(P.idx_tb)), '--', 'LineWidth', 1.8, 'Color', [0, 1, 0]);  % 绿色（攻击信号和估计信号的残差）
grid on; yl = ylim; 
add_attack_bg(yl);
xlabel('time(s)', 'Interpreter', 'tex');
ylabel('Signal Value', 'Interpreter', 'tex');
legend([h1, h2, h3], {'Attack signal ($a_u(t)$)', 'Estimated signal ($\hat{a}_u(t)$)', 'Residual ($a_u(t) - \hat{a}_u(t)$)'}, ...
    'Interpreter', 'latex', 'Location', 'best');
title('Comparison of Attack, Estimation, and Residual Signals', 'Interpreter', 'latex');  % 修改标题，更清晰地描述图表内容
box on;
% (4) Equivalent injected term entering plant 图（比较两种情况的扰动）
Bu1 = zeros(1, length(P.tb));
Bu2 = zeros(1, length(P.tb));
for kk = 1:length(P.tb)
    Bu1(kk) = norm(P.B * info1.a_u(P.idx_tb(kk)), 2);  % 无补偿：Δu=a_u
    Bu2(kk) = norm(P.B * (info2.a_u(P.idx_tb(kk)) - info2.ahat(P.idx_tb(kk))), 2);  % 补偿后：Δu=a_u-ahat
end
box on;
figure; hold on;
h1 = plot(P.tb, Bu1, '--', 'LineWidth', 1.6, 'Color', [1, 0, 0]);  % 红色（无补偿的扰动）
h2 = plot(P.tb, Bu2, '-.', 'LineWidth', 1.6, 'Color', [0, 1, 0]);  % 绿色（补偿后的扰动）
grid on; yl = ylim; add_attack_bg(yl);
xlabel('time(s)', 'Interpreter', 'tex');
ylabel('Injected Disturbance $\|B \Delta u(t)\|_2$', 'Interpreter', 'latex');  % 修改y轴标签，表示扰动的大小
legend([h1, h2], {'FDI (no compensation)', 'FDI with compensation'}, ...
    'Interpreter', 'latex', 'Location', 'best');
title('Equivalent injected disturbance ', 'Interpreter', 'latex');
box on;
%% ===================================================================== 
%%                           子函数：run_case
function [X, info] = run_case(P, enable_attack, enable_comp)
    X  = zeros(4, P.T+1);
    u  = zeros(1, P.T+1);
    e  = zeros(4, P.T+1);
    epsilon_t = zeros(1, P.T+1);  % 动态阈值初始化

    % 初始化触发时刻的数组
    Tk = [];  % 记录触发时刻的数组

    for p = 1:P.Ta
        X(:,p) = P.X0;
    end

    tk = 0; M = 0; Tau = 0;
    u_prev = 0;
    is_triggered = false;

    a_u = 0;
    a_u_hist = zeros(1, P.T+1);
    honeypot_hist = zeros(1, P.T+1);

    % A版补偿：ahat 跟踪真实 a_u（只在报警时）
    ahat = 0;
    ahat_max = 0.3;
    beta_hat = 0.25;
    leak = 0.01;
    ahat_hist = zeros(1, P.T+1);

    for p = P.Ta : P.T

        if mod(p,5) == 0
            M = M + 1;
        end

        % 扰动
        w_t = [0.1*sin(p); -0.2*sin(p); 0; 0];

        % 是否攻击区间
        is_attack = false; idx_hit = 0;
        if enable_attack
            for ii = 1:P.num_attacks
                if p >= P.attack_start(ii) && p <= P.attack_end(ii)
                    is_attack = true; idx_hit = ii; break;
                end
            end
        end

        % 名义控制
        p_del = max(1, p - Tau);
        u_nom = -P.K * P.C * X(:, p_del) + P.K * P.C * e(:, p);

        % 攻击信号：分段常值
        if is_attack
            a_u = P.a_u_piece(idx_hit);
        else
            a_u = 0;
        end
        a_u_hist(p) = a_u;

        % 蜜罐报警（当前用 is_attack 代替）
        honeypot_flag = is_attack;
        honeypot_hist(p) = honeypot_flag;

        % 估计器（A版：用真实 a_u 验证补偿结构）
        if enable_comp
            if honeypot_flag
                a_meas = a_u;
                ahat = (1 - beta_hat)*ahat + beta_hat*a_meas;
            else
                ahat = (1 - leak)*ahat;
            end
        else
            ahat = 0;
        end
        ahat = min(max(ahat, -ahat_max), ahat_max);
        ahat_hist(p) = ahat;

        % 实际输入：三工况
        if enable_attack
            if enable_comp && honeypot_flag
                u_apply = u_nom + a_u - ahat;
            else
                u_apply = u_nom + a_u;
            end
        else
            u_apply = u_nom;
        end

        % hold逻辑：非触发且非攻击时保持
        if is_triggered || is_attack
            u(:, p+1) = u_apply;
        else
            u(:, p+1) = u_prev;
        end
        u_prev = u(:, p+1);

        % 状态更新
        X(:, p+1) = X(:, p) + P.h*(P.A*X(:, p) + P.B*u(:, p+1) + P.F*w_t);

        % 动态阈值
        epsilon_t(p+1) = 0.05 + (0.4 - 0.05) * exp(-e(:, p)' * e(:, p));

        % 误差（安全索引）
        idx_tk = round(tk / P.h) + P.Ta;
        idx_tk = min(max(idx_tk, 1), P.T+1);

        idx_samp = 5*M + P.Ta;
        idx_samp = min(max(idx_samp, 1), P.T+1);

        e(:, p+1) = X(:, idx_tk) - X(:, idx_samp);

        % 触发判断
      % 触发时记录
if e(:, p+1)' * P.Omega * e(:, p+1) >= epsilon_t(p+1) * (X(:, idx_tk)' * P.Omega * X(:, idx_tk))
    tk = 5*M*P.h;
    Tau = fix((P.tau((p - P.Ta) * P.d)) / P.d);
    is_triggered = true;
    Tk = [Tk; p];  % 记录触发时刻
    disp(['Trigger at time: ', num2str(tk)]);
else
    is_triggered = false;
end

    end

    % 返回触发时刻和相关信息
    info.a_u = a_u_hist;
    info.ahat = ahat_hist;
    info.honeypot = honeypot_hist;
    info.epsilon_t = epsilon_t;  % 将 epsilon_t 作为输出返回
    info.Tk = Tk;  % 将 Tk 作为输出返回
end
