// Pigment grading precedes lighting, so clouds, sunset and moonlight remain shared.
vec3 pond_submerged_pigment(vec3 pigment) {
	float value=dot(pigment,vec3(0.299,0.587,0.114));
	vec3 quieter=mix(vec3(value),pigment,0.86);
	vec3 jade=quieter*vec3(0.72,1.04,1.02)+vec3(0.002,0.008,0.007);
	return mix(pigment,jade,0.60);
}
vec3 pond_bank_pigment(vec3 pigment) {
	float value=dot(pigment,vec3(0.299,0.587,0.114));
	return mix(pigment,mix(vec3(value),pigment,0.78)*vec3(0.88,0.97,0.95),0.65);
}
vec3 pond_lotus_pigment(vec3 pigment) {
	float value=dot(pigment,vec3(0.299,0.587,0.114));
	// Quiet dark centres / bright rims without painting the aged tissue green.
	float aged=smoothstep(-0.025,0.065,pigment.r-pigment.g);
	float soft_value=mix(value,0.46,0.22*(1.0-aged*0.70));
	vec3 softer=pigment+vec3(soft_value-value);
	return mix(softer,vec3(soft_value),0.12*(1.0-aged*0.75));
}
vec3 pond_lotus_flower_pigment(vec3 pigment) {
	// Keep rose / ivory petal layering, with dusty tips and ochre stamens.
	// Compress strong pigment most; pale tissue keeps its warm paper colour.
	// Grade before shared lighting, without lifting folds or changing opacity.
	float value=dot(pigment,vec3(0.299,0.587,0.114));
	float chroma=max(max(pigment.r,pigment.g),pigment.b)-min(min(pigment.r,pigment.g),pigment.b);
	float saturation=mix(0.62,0.48,smoothstep(0.12,0.42,chroma));
	vec3 ivory=vec3(value)*vec3(1.015,1.0,0.98);
	vec3 softer=mix(ivory,pigment,saturation);
	float highlight=smoothstep(0.45,0.90,value);
	softer*=1.0-highlight*0.16;
	float fold=1.0-smoothstep(0.30,0.62,value);
	return mix(softer,softer*vec3(0.90,1.0,0.97),fold*0.25);
}
