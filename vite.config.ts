import {defineConfig} from 'vite';
import react from '@vitejs/plugin-react';
import {VitePWA} from 'vite-plugin-pwa';
export default defineConfig(({mode})=>({base:mode==='mobile'?'./':mode==='production'?`/${process.env.GITHUB_REPOSITORY?.split('/')[1]||'visa-em'}/`:'/',plugins:[react(),...(mode==='mobile'?[]:[VitePWA({registerType:'autoUpdate',manifest:{name:'Виза Эм',short_name:'Виза Эм',description:'Пограничный контроль Эмилюкса',theme_color:'#330610',background_color:'#101b30',display:'standalone',lang:'ru',icons:[{src:'icon.svg',sizes:'any',type:'image/svg+xml',purpose:'any maskable'}]},workbox:{globPatterns:['**/*.{js,css,html,svg,png,webp}'],navigateFallbackDenylist:[/^\/rest\//],runtimeCaching:[]}})])]}));
