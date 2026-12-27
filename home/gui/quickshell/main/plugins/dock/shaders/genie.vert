#version 440
// A window drawn into the dock like a genie into its lamp: its sides bend
// towards the icon while its rows slide in after each other. Rebuild with:
//   nix shell nixpkgs#qt6.qtshadertools -c qsb --qt6 -o genie.vert.qsb genie.vert
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress; // 0 at the window, 1 in the dock
    float genie;    // 1 bends, 0 only scales
    float edge;     // of the dock: 0 bottom, 1 top, 2 left, 3 right
    vec4 from;      // x, y, width, height
    vec4 to;
};

void main()
{
    vec2 uv = qt_MultiTexCoord0;
    qt_TexCoord0 = uv;

    vec2 straight = mix(from.xy + uv * from.zw, to.xy + uv * to.zw, progress);

    // Worked out as if the dock were at the bottom, in lengths towards it.
    bool side = edge > 1.5;
    bool flipped = edge > 0.5 && edge < 2.5;
    float sign = flipped ? -1.0 : 1.0;
    float along = side ? uv.y : uv.x;
    float deep = side ? uv.x : uv.y;
    float start = side ? from.x : from.y;
    float length = side ? from.z : from.w;
    float goal = side ? to.x + to.z * 0.5 : to.y + to.w * 0.5;
    float fromAcross = side ? from.y : from.x;
    float fromWide = side ? from.w : from.z;
    float toAcross = side ? to.y : to.x;
    float toWide = side ? to.w : to.z;

    float far = flipped ? start + length : start;
    float room = max(1.0, (goal - far) * sign);
    float bend = smoothstep(0.0, 0.45, progress);
    float slide = smoothstep(0.2, 1.0, progress);

    float gone = (flipped ? 1.0 - deep : deep) * length;
    float reached = min(room, gone + slide * room);
    float pull = smoothstep(0.0, 1.0, reached / room) * bend;
    float across = mix(fromAcross, toAcross, pull) + along * mix(fromWide, toWide, pull);
    float depth = far + sign * reached;
    vec2 bent = side ? vec2(depth, across) : vec2(across, depth);

    gl_Position = qt_Matrix * vec4(mix(straight, bent, genie), 0.0, 1.0);
}
