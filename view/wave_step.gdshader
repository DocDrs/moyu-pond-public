// 固定步长二维波动方程；RGBA8保存两帧16位有符号高度。
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D history : filter_linear, repeat_disable;
uniform sampler2D coast : filter_nearest, repeat_disable;
uniform vec2 texel;
uniform vec2 transport_uv = vec2(0.0);
uniform vec4 impulses[8]; // xy归一化位置，z振幅，w半径（网格格数）
uniform bool reset = false;
uniform float wave_c2 = 0.36;
uniform float step_ratio = 1.0;
float unpack_height(vec2 v) { return (dot(v*255.0,vec2(256.0,1.0))-32768.0)/8192.0; }
vec2 pack_height(float h) {
    float v = floor(clamp(h*8192.0+32768.0,0.0,65535.0)+0.5);
    return vec2(floor(v/256.0),mod(v,256.0))/255.0;
}
float neighbor(vec2 uv, float center) {
    if (texture(coast,uv).r<0.5) { return center; }
    return unpack_height(texture(history,uv).rg);
}
void fragment() {
    vec2 mask = texture(coast,UV).rg;
    vec2 origin=UV-transport_uv;
    vec4 old = texture(history,origin);
    float h = reset ? 0.0 : unpack_height(old.rg);
    float prev = reset ? 0.0 : unpack_height(old.ba);
    float lap = reset ? 0.0 : neighbor(origin+vec2(texel.x,0),h)+neighbor(origin-vec2(texel.x,0),h)
        +neighbor(origin+vec2(0,texel.y),h)+neighbor(origin-vec2(0,texel.y),h)-4.0*h;
    // c*dt/dx=0.6，低于二维稳定上限；岸边吸收能量。
    float next = (2.0*h-prev+wave_c2*lap)*pow(mix(0.90,0.985,mask.g),step_ratio);
    for (int i=0;i<8;i++) {
        if (impulses[i].z==0.0) { continue; }
        vec2 d = (UV-impulses[i].xy)/texel;
        float r2 = dot(d,d)/(impulses[i].w*impulses[i].w);
        // 零净体积扰动，避免不断落雨抬高整个水面。
        float bump = (1.0-r2*0.5)*exp(-r2*0.5)*impulses[i].z;
        next += bump;
        h += bump;
    }
    if (mask.r<0.5) { next=0.0; h=0.0; }
    COLOR=vec4(pack_height(clamp(next,-3.5,3.5)),pack_height(clamp(h,-3.5,3.5)));
}
