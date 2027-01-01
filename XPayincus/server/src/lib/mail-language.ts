export type MailLocale = 'zh-CN' | 'zh-TW' | 'en'

// The dashboard sends one locale. Redirects such as OAuth can send a browser preference list.
export function mailLocale(preference?: string): MailLocale {
    let best = 0
    let locale: MailLocale = 'zh-CN'
    for (const item of (preference || '').toLowerCase().split(',')) {
        const [tag, weight] = item.trim().split(/\s*;\s*q=/)
        const q = weight === undefined ? 1 : Number(weight)
        if (!(q > best && q <= 1) || !/^(en|zh)(-|$)/.test(tag)) continue
        best = q
        locale = tag.startsWith('en') ? 'en' : /-(tw|hk|mo|hant)(-|$)/.test(tag) ? 'zh-TW' : 'zh-CN'
    }
    return locale
}

export const mailCopy = {
    'zh-CN': {
        footer: '此邮件由系统自动发送，请勿回复。',
        greeting: '您好，',
        code: '验证码',
        note: '注意',
        expires: (minutes: number) => `此验证码将在 ${minutes} 分钟后失效。`,
        register: (brand: string) => `您正在注册 ${brand} 账户。请使用以下验证码完成注册。`,
        change_email: (brand: string) => `您正在修改 ${brand} 账户邮箱地址。请使用以下验证码验证新邮箱。`,
        reset_password: (brand: string) => `您正在重置 ${brand} 账户密码。请使用以下验证码完成操作。`,
        two_factor_login: (brand: string) => `您正在登录 ${brand} 账户。请使用以下验证码完成双因素验证。`,
        ignore: '请勿泄露验证码。如果您没有发起请求，请忽略此邮件。若继续收到此类邮件，请检查账户安全并及时修改密码。',
        operation: '敏感操作验证',
        confirm: (name: string) => `您正在尝试执行「${name}」操作。请使用以下验证码确认。`,
        safeguard: '请勿将此验证码透露给任何人。如果这不是您本人的操作，请立即修改账户密码并检查账户安全。',
        security: '安全提醒',
        both: '新设备和新 IP 地址登录',
        device: '新设备登录',
        address: '新 IP 地址登录',
        activity: '我们检测到您的账户有一次新的登录活动。',
        details: '登录详情',
        loginTime: '登录时间',
        ip: 'IP 地址',
        agent: '设备',
        secure: '如果这是您本人的操作，请忽略此邮件。否则，请立即登录您的账户并修改密码。'
    },
    'zh-TW': {
        footer: '系統自動寄送此郵件，請勿回覆。',
        greeting: '您好，',
        code: '驗證碼',
        note: '提醒',
        expires: (minutes: number) => `此驗證碼將於 ${minutes} 分鐘後失效。`,
        register: (brand: string) => `您正在註冊 ${brand} 帳號。請使用以下驗證碼完成註冊。`,
        change_email: (brand: string) => `您正在變更 ${brand} 帳號的電子郵件地址。請使用以下驗證碼驗證新信箱。`,
        reset_password: (brand: string) => `您正在重設 ${brand} 帳號密碼。請使用以下驗證碼完成操作。`,
        two_factor_login: (brand: string) => `您正在登入 ${brand} 帳號。請使用以下驗證碼完成雙因素驗證。`,
        ignore: '請勿洩漏驗證碼。若您未提出申請，請忽略此郵件。若持續收到這類郵件，請檢查帳號安全並儘快變更密碼。',
        operation: '敏感操作驗證',
        confirm: (name: string) => `您正在執行「${name}」操作。請使用以下驗證碼確認。`,
        safeguard: '請勿將驗證碼提供給任何人。若非本人操作，請立即變更帳號密碼並檢查帳號安全。',
        security: '安全提醒',
        both: '從新裝置與新 IP 位址登入',
        device: '從新裝置登入',
        address: '從新 IP 位址登入',
        activity: '系統偵測到您的帳號有新的登入活動。',
        details: '登入詳情',
        loginTime: '登入時間',
        ip: 'IP 位址',
        agent: '裝置',
        secure: '若為本人操作，請忽略此郵件。若非本人操作，請立即登入帳號並變更密碼。'
    },
    en: {
        footer: 'This is an automated email. Please do not reply.',
        greeting: 'Hello, ',
        code: 'Verification code',
        note: 'Important',
        expires: (minutes: number) => `This code expires in ${minutes} minutes.`,
        register: (brand: string) => `Enter the code below to finish creating your ${brand} account.`,
        change_email: (brand: string) => `Enter the code below to verify the new email address for your ${brand} account.`,
        reset_password: (brand: string) => `Enter the code below to reset your ${brand} account password.`,
        two_factor_login: (brand: string) => `Enter the code below to complete two-factor verification for your ${brand} account.`,
        ignore: 'Never share this code. If you did not request it, ignore this email. If requests continue, check your account security and change your password.',
        operation: 'Confirm a sensitive action',
        confirm: (name: string) => `Enter the code below to confirm “${name}”.`,
        safeguard: 'Never share this code. If you did not request this action, change your password immediately and check your account security.',
        security: 'Security alert',
        both: 'Sign-in from a new device and IP address',
        device: 'Sign-in from a new device',
        address: 'Sign-in from a new IP address',
        activity: 'We detected a new sign-in to your account.',
        details: 'Sign-in details',
        loginTime: 'Sign-in time',
        ip: 'IP address',
        agent: 'Device',
        secure: 'If you recognize this activity, ignore this email. Otherwise, sign in to your account and change your password immediately.'
    }
}
